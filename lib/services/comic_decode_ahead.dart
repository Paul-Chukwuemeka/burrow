import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

/// How much sharper than strictly display-fit a comic page decodes, so mild
/// pinch-zoom stays crisp. Decodes are still capped at native resolution.
const comicDecodeHeadroom = 1.5;

/// A page decode never exceeds a 2048 px dimension (defensive: the codec's
/// sweet spot for giant scans).
const comicMaxDecodeDimension = 2048;

/// A page decode never uses more than 4 M pixels (~16 MB RGBA), bounding the
/// image-cache working set for the decode-ahead window.
const comicMaxDecodePixels = 4 * 1024 * 1024;

/// Pixel dimensions to decode a comic page at, or null when the page has no
/// usable intrinsic size (the reader then decodes at natural resolution,
/// matching the pre-decode-ahead behavior).
///
/// The scale is computed from how the page actually fits the viewport
/// ([fit]), scaled up by the device's pixel ratio and [comicDecodeHeadroom],
/// then clamped to the native size so nothing is upsampled. Potential gap:
/// `Image.memory(cacheWidth:, cacheHeight:)` resizes to *exactly* the two
/// given dimensions, so these must preserve the intrinsic aspect ratio —
/// hence the single shared [displayScale] for both axes.
(int, int)? comicPageDecodeBounds({
  required BoxFit fit,
  required Size viewport,
  required double devicePixelRatio,
  required (int, int)? intrinsic,
}) {
  final (naturalWidth, naturalHeight) = intrinsic ?? (0, 0);
  if (naturalWidth <= 0 ||
      naturalHeight <= 0 ||
      viewport.width <= 0 ||
      viewport.height <= 0 ||
      devicePixelRatio <= 0) {
    return null;
  }
  final displayScale = switch (fit) {
    BoxFit.fitWidth => viewport.width / naturalWidth,
    BoxFit.fitHeight => viewport.height / naturalHeight,
    BoxFit.contain => math.min(
      viewport.width / naturalWidth,
      viewport.height / naturalHeight,
    ),
    // BoxFit.fill/cover/none are not offered by the reader's fit mode; treat
    // them like contain so the switch stays exhaustive.
    _ => math.min(
      viewport.width / naturalWidth,
      viewport.height / naturalHeight,
    ),
  };
  if (displayScale <= 0 || displayScale.isNaN) return null;
  final decodeScale = math.min(
    displayScale * devicePixelRatio * comicDecodeHeadroom,
    1.0, // never decode above the page's native resolution
  );
  var width = (naturalWidth * decodeScale).floor();
  var height = (naturalHeight * decodeScale).floor();
  // Aspect-preserving caps: dimension overflow and the pixel budget both
  // shrink both axes together — the resize codec distorts when both target
  // dimensions are given, so these must stay aspect-correct.
  const maxDimension = comicMaxDecodeDimension;
  if (width > maxDimension || height > maxDimension) {
    final shrink = math.max(width / maxDimension, height / maxDimension);
    width = (width / shrink).floor();
    height = (height / shrink).floor();
  }
  if (width * height > comicMaxDecodePixels) {
    final shrink = math.sqrt(comicMaxDecodePixels / (width * height));
    width = (width * shrink).floor();
    height = (height * shrink).floor();
  }
  return (width.clamp(1, maxDimension), height.clamp(1, maxDimension));
}

/// The exact extended-image provider used for a comic page render and its
/// decode-ahead warmup.
///
/// Both call sites must build this through [comicPageImageProvider]: the
/// image cache keys on the provider value, and `Image.memory(cacheWidth:)`
/// would construct its own `ResizeImage` with a different upscaling flag,
/// which can miss the warmed entry. Building it here — once — keeps the key
/// reliable and lets `ResizeImage(…, allowUpscaling: false)` cap decodes at
/// native resolution.
ImageProvider comicPageImageProvider(Uint8List bytes, (int, int) bounds) =>
    ResizeImage(
      MemoryImage(bytes),
      width: bounds.$1,
      height: bounds.$2,
      allowUpscaling: false,
    );

/// Loads one page's bytes, or null when [index] is out of range or the page
/// cannot be fetched.
typedef ComicPageBytesLoader = Future<Uint8List?> Function(int index);

/// Decode target for page [index], or null to skip (unknown intrinsic size).
typedef ComicBoundsResolver = (int, int)? Function(int index);

/// Submits [provider] for caching — production wires this to
/// `precacheImage(provider, context)`; tests record instead. Returning a
/// future lets the scheduler count the actual decode until it settles.
typedef ComicImageWarmer = FutureOr<void> Function(ImageProvider provider);

/// Default queue shape, overridable at build time for device experiments.
/// Byte reads and image warmups have separate concurrency limits, and match
/// the page-byte cache and decoded-image pixel budget independently.
const int comicDecodeAheadDefaultWindow = int.fromEnvironment(
  'BURROW_COMIC_DECODE_WINDOW',
  defaultValue: 1,
);
const int comicDecodeAheadDefaultMaxWarmups = int.fromEnvironment(
  'BURROW_COMIC_DECODE_WARMUPS',
  defaultValue: 1,
);
const int comicDecodeAheadDefaultMaxReads = int.fromEnvironment(
  'BURROW_COMIC_DECODE_READS',
  defaultValue: 2,
);

/// Decodes comic pages ahead of the visible one into Flutter's image cache,
/// so flipping paints instantly instead of decoding at press time.
///
/// Page bytes come from the active source; CBR currently holds every page
/// from parse. This cache adds an async decode per page, evaluated over a
/// window around the reader position. Both the ahead pass and the rendering
/// widget must build the same `ResizeImage(MemoryImage(bytes))` provider; the
/// produced `Uint8List` keeps instance identity in the byte LRU, so the two
/// constructions hit the same image-cache key exactly.
///
/// Work is queued in reading priority: the visible page first, then nearby
/// pages toward the direction of travel. A bounded number of prefetches and
/// actual image warmups run at once. Jumping, resetting, or disposing drops
/// queued work and invalidates in-flight results without cancelling futures
/// that the platform cannot cancel.
class ComicDecodeAhead {
  ComicDecodeAhead({
    required this.loadBytes,
    required this.resolveBounds,
    required this.warmup,
    this.window = comicDecodeAheadDefaultWindow,
    int maxConcurrentReads = comicDecodeAheadDefaultMaxReads,
    int maxConcurrentWarmups = comicDecodeAheadDefaultMaxWarmups,
    this.onSkip,
    this.onEvict,
  }) : maxConcurrentReads = math.max(1, maxConcurrentReads),
       maxConcurrentWarmups = math.max(1, maxConcurrentWarmups);

  /// Pages prefetched on each side of the reader position.
  int window;

  /// Maximum page-byte loads active at once (separate byte-cache budget).
  final int maxConcurrentReads;

  /// Maximum image warmups actually in flight at once (decoded-image budget).
  final int maxConcurrentWarmups;

  final ComicPageBytesLoader loadBytes;
  final ComicBoundsResolver resolveBounds;
  final ComicImageWarmer warmup;

  /// Observability hook for a page that cannot be decoded.
  final void Function(int index, Object reason)? onSkip;

  /// Called when a warmed page leaves the active window (or on reset/dispose)
  /// so the caller can drop its decoded image from the image cache.
  final void Function(ImageProvider provider)? onEvict;

  final Map<int, _DecodeTicket> _tickets = {};
  final List<int> _order = [];
  final List<int> _queue = [];
  final List<Completer<void>> _idleWaiters = [];
  int? _lastCenter;
  int _direction = 1;
  int _readsActive = 0;
  int _warmupsActive = 0;
  bool _disposed = false;

  /// Resolves once all currently pending work settles (never throws).
  Future<void> get debugIdle {
    if (_isIdle) return Future<void>.value();
    final completer = Completer<void>();
    _idleWaiters.add(completer);
    return completer.future;
  }

  /// Requests decodes in [center]'s window, prioritizing visible pages and
  /// pages in the direction of travel. A nonzero [direction] overrides the
  /// direction inferred from center changes.
  ///
  /// Idempotent per page: queued, in-flight, and already-warmed pages dedupe.
  /// Finished tickets stay while inside the window so repeating advance is
  /// free; they are pruned when the window moves away, and revisiting re-warms
  /// (cheap when the image cache still holds the frame, a fresh decode when it
  /// does not).
  void advance(int center, {int? direction}) {
    if (_disposed) return;
    final previous = _lastCenter;
    if (direction != null && direction != 0) {
      _direction = direction > 0 ? 1 : -1;
    } else if (previous != null && center != previous) {
      _direction = center > previous ? 1 : -1;
    }
    _lastCenter = center;

    final order = _desiredOrder(center, _direction);
    final keep = order.toSet();
    final removed = <int>[];
    final evicted = <ImageProvider>[];
    _tickets.forEach((index, ticket) {
      if (keep.contains(index)) return;
      ticket.stale = true;
      if (!ticket.done.isCompleted) ticket.done.complete();
      removed.add(index);
      final provider = ticket.provider;
      if (provider != null) evicted.add(provider);
    });
    for (final index in removed) {
      _tickets.remove(index);
    }
    for (final provider in evicted) {
      _evict(provider);
    }

    _order
      ..clear()
      ..addAll(order);
    for (final index in order) {
      _tickets.putIfAbsent(index, () => _DecodeTicket(index));
    }
    _queue.clear();
    for (final index in order) {
      final ticket = _tickets[index]!;
      if (ticket.phase == _DecodePhase.queued) _queue.add(index);
    }
    _pump();
    _notifyIdle();
  }

  /// Drops all bookkeeping (called when the provider or book changes).
  void reset() {
    final evicted = <ImageProvider>[];
    for (final ticket in _tickets.values) {
      ticket.stale = true;
      if (!ticket.done.isCompleted) ticket.done.complete();
      final provider = ticket.provider;
      if (provider != null) evicted.add(provider);
    }
    _tickets.clear();
    _order.clear();
    _queue.clear();
    _lastCenter = null;
    _direction = 1;
    for (final provider in evicted) {
      _evict(provider);
    }
    _notifyIdle();
  }

  void _evict(ImageProvider provider) {
    try {
      onEvict?.call(provider);
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    reset();
  }

  /// Indices in the current window (test/debug observability).
  @visibleForTesting
  Set<int> get debugDecoded => _tickets.keys.toSet();

  @visibleForTesting
  int get debugActiveReads => _readsActive;

  @visibleForTesting
  int get debugActiveWarmups => _warmupsActive;

  List<int> _desiredOrder(int center, int direction) {
    final order = <int>[];
    final span = math.max(0, window);
    for (var distance = 0; distance <= span; distance++) {
      if (distance == 0) {
        order.add(center);
        continue;
      }
      final ahead = center + direction * distance;
      final behind = center - direction * distance;
      if (ahead >= 0) order.add(ahead);
      if (behind >= 0 && behind != ahead) order.add(behind);
    }
    return order;
  }

  bool get _isIdle {
    if (_queue.isNotEmpty || _readsActive > 0 || _warmupsActive > 0) {
      return false;
    }
    for (final ticket in _tickets.values) {
      if (!ticket.done.isCompleted) return false;
    }
    return true;
  }

  void _notifyIdle() {
    if (!_isIdle || _idleWaiters.isEmpty) return;
    final waiters = List<Completer<void>>.of(_idleWaiters);
    _idleWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
  }

  void _pump() {
    if (_disposed) return;
    while (_readsActive < maxConcurrentReads && _queue.isNotEmpty) {
      final index = _queue.removeAt(0);
      final ticket = _tickets[index];
      if (ticket == null ||
          ticket.stale ||
          ticket.phase != _DecodePhase.queued) {
        continue;
      }
      ticket.phase = _DecodePhase.reading;
      _readsActive++;
      unawaited(_load(index, ticket));
    }
    for (final index in _order) {
      if (_warmupsActive >= maxConcurrentWarmups) break;
      final ticket = _tickets[index];
      if (ticket == null ||
          ticket.stale ||
          ticket.phase != _DecodePhase.readyToWarm) {
        continue;
      }
      final provider = ticket.provider;
      if (provider == null) continue;
      ticket.phase = _DecodePhase.warming;
      _warmupsActive++;
      unawaited(_warm(index, ticket, provider));
    }
  }

  void _completeTicket(_DecodeTicket ticket) {
    ticket.phase = _DecodePhase.done;
    if (!ticket.done.isCompleted) ticket.done.complete();
  }

  void _skip(int index, Object reason) {
    try {
      onSkip?.call(index, reason);
    } catch (_) {}
  }

  Future<void> _load(int index, _DecodeTicket ticket) async {
    try {
      final bytes = await loadBytes(index);
      if (_disposed || ticket.stale || !identical(_tickets[index], ticket)) {
        return;
      }
      if (bytes == null || bytes.isEmpty) {
        _skip(index, 'no bytes');
        _completeTicket(ticket);
        return;
      }
      final bounds = resolveBounds(index);
      if (bounds == null) {
        _skip(index, 'no bounds');
        _completeTicket(ticket);
        return;
      }
      ticket.provider = comicPageImageProvider(bytes, bounds);
      ticket.phase = _DecodePhase.readyToWarm;
    } catch (error) {
      if (!_disposed && !ticket.stale && identical(_tickets[index], ticket)) {
        _skip(index, error);
        _completeTicket(ticket);
      }
    } finally {
      _readsActive--;
      if (!_disposed) _pump();
      _notifyIdle();
    }
  }

  Future<void> _warm(
    int index,
    _DecodeTicket ticket,
    ImageProvider provider,
  ) async {
    try {
      await Future<void>.sync(() => warmup(provider));
      if (_disposed || ticket.stale || !identical(_tickets[index], ticket)) {
        return;
      }
      _completeTicket(ticket);
    } catch (error) {
      if (!_disposed && !ticket.stale && identical(_tickets[index], ticket)) {
        _skip(index, error);
        _completeTicket(ticket);
      }
    } finally {
      _warmupsActive--;
      if (!_disposed) _pump();
      _notifyIdle();
    }
  }
}

enum _DecodePhase { queued, reading, readyToWarm, warming, done }

/// Tracks one requested page through its byte read and image warmup.
class _DecodeTicket {
  _DecodeTicket(this.index);

  final int index;
  final Completer<void> done = Completer<void>();
  _DecodePhase phase = _DecodePhase.queued;
  ImageProvider? provider;
  bool stale = false;
}
