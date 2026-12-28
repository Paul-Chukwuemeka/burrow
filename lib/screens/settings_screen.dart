import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_version.dart';
import '../config/features.dart';
import '../theme/touch_target.dart';
import '../theme/motion.dart';
import '../models/neural_voice.dart';
import '../models/reader_settings.dart';
import '../services/backup_service.dart';
import '../services/dictionary_router.dart';
import '../services/dictionary_service.dart';
import '../services/external_dictionary_service.dart';
import '../services/library_service.dart';
import '../services/neural_tts_platform.dart';
import '../services/read_aloud_platform.dart';
import '../theme/burrow_tokens.dart';
import '../widgets/backup_preview_sheet.dart';
import '../widgets/linear_progress_indicator.dart';
import '../widgets/m3_loading_indicator.dart';
import '../widgets/read_aloud_popup.dart';
import '../widgets/toast.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.library,
    this.autoDownloadDictionary = false,
    this.pickFolder = _defaultPickFolder,
    this.readAloudEngine,
    this.neuralTts,
  });

  final LibraryService library;
  final bool autoDownloadDictionary;

  /// Injectable for tests; production uses the platform channels.
  final ReadAloudEngine? readAloudEngine;
  final NeuralTtsClient? neuralTts;

  /// Seeded by tests; production picks a folder via the system picker.
  final Future<String?> Function() pickFolder;

  static Future<String?> _defaultPickFolder() => FilePicker.getDirectoryPath();

  static void show(
    BuildContext context, {
    required LibraryService library,
    bool autoDownloadDictionary = false,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => SettingsScreen(
          library: library,
          autoDownloadDictionary: autoDownloadDictionary,
        ),
      ),
    );
  }

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const _version = '1.0.0';
  static const _defaultUiFontOption = '__default_ui_font__';
  ReaderSettings get _s => widget.library.settings;

  late final ReadAloudEngine _speech;
  late final NeuralTtsClient _neuralTts;
  List<ReadAloudVoice> _readAloudVoices = const [];

  bool _backingUp = false;
  bool _restoring = false;

  Future<void> _backUpLibrary() async {
    if (_backingUp) return; // A second tap or a retry cannot start twice.
    setState(() => _backingUp = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final archive = await captureBackup(
        db: widget.library.database,
        prefs: prefs,
        appVersion: burrowAppVersion,
      );
      final dir = await getTemporaryDirectory();
      final file = File(
        p.join(dir.path, 'burrow-backup-${_fileDate(DateTime.now())}.zip'),
      );
      await file.writeAsBytes(encodeBackupArchive(archive));
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
      if (!mounted) return;
      BurrowToast.show(context, 'Backup ready');
    } catch (e, stack) {
      debugPrint('Backup failed: $e\n$stack');
      if (!mounted) return;
      BurrowToast.show(
        context,
        'Could not create the backup',
        actionLabel: 'Retry',
        onAction: _backUpLibrary,
      );
    } finally {
      if (mounted) setState(() => _backingUp = false);
    }
  }

  Future<void> _restoreFromBackup() async {
    if (_restoring) return; // One restore at a time.
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    if (picked.isEmpty) return;
    final bytes = await picked.single.readAsBytes();
    if (bytes.isEmpty) return;

    setState(() => _restoring = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final database = widget.library.database;
      final decoded = decodeBackupArchive(
        bytes,
        supportedSchemaVersion: database.schemaVersion,
      );
      if (!mounted) return;

      final confirmed = await showBackupPreviewSheet(
        context,
        counts: decoded.manifest.counts,
        exportedAt: DateTime.fromMillisecondsSinceEpoch(
          decoded.manifest.exportedAt,
        ),
        appVersion: decoded.manifest.appVersion,
      );
      if (confirmed != true) return;

      final plan = planBackupMerge(
        local: await readLocalBackupState(db: database, prefs: prefs),
        manifest: decoded.manifest,
      );
      final result = await applyBackupMerge(
        db: database,
        prefs: prefs,
        plan: plan,
        covers: decoded.covers,
      );
      await widget.library.load();
      if (!mounted) return;
      BurrowToast.show(context, result.summary);
    } on BackupFormatException catch (e) {
      if (!mounted) return;
      BurrowToast.show(context, e.message);
    } catch (_) {
      if (!mounted) return;
      BurrowToast.show(
        context,
        'Could not restore that backup',
        actionLabel: 'Retry',
        onAction: _restoreFromBackup,
      );
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  static String _fileDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  String get _defaultDictionarySubtitle {
    final raw = _s.defaultDictionary;
    if (raw == null) return 'Ask every time';
    if (raw == ExternalDictionaryService.burrowChoice) {
      return 'Built-in (always)';
    }
    final label = _extAppLabels[raw];
    return '${label ?? raw} (always)';
  }

  bool _dictDownloading = false;
  double _dictProgress = 0;
  String? _dictError;
  bool _dictReady = false;
  String _dictStatus = '';

  /// External dictionary app labels found when the screen opened; a package
  /// not in the map shows its raw package name in the subtitle.
  final _extAppLabels = <String, String>{};

  @override
  void initState() {
    super.initState();
    _speech = widget.readAloudEngine ?? ReadAloudPlatform();
    _neuralTts = widget.neuralTts ?? NeuralTtsPlatform();
    unawaited(_loadReadAloudVoices());
    ExternalDictionaryService.listApps().then((apps) {
      for (final app in apps) {
        _extAppLabels[app.packageName] = app.label;
      }
      if (mounted) setState(() {});
    });
    _dictReady = DictionaryService.instance.isDownloaded;
    if (widget.autoDownloadDictionary && !_dictReady) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startDictDownload());
    }
  }

  @override
  void dispose() {
    if (widget.readAloudEngine == null) _speech.dispose();
    super.dispose();
  }

  void _update(void Function() mutate) {
    setState(mutate);
    widget.library.saveSettings();
  }

  Future<List<ReadAloudVoice>> _loadReadAloudVoices() async {
    List<ReadAloudVoice> system;
    try {
      system = await _speech.listVoices();
    } catch (_) {
      system = const [];
    }
    List<ReadAloudVoice> neural;
    try {
      neural = (await _neuralTts.listVoices())
          .map(
            (voice) => ReadAloudVoice(
              name: voice.id,
              label: voice.label,
              engine: ReadAloudEngineKind.neural,
              downloaded: voice.downloaded,
            ),
          )
          .toList();
    } catch (_) {
      neural = const [];
    }
    final voices = [...neural, ...system];
    if (!mounted) return voices;
    setState(() => _readAloudVoices = voices);
    return voices;
  }

  Future<void> _setReadAloudVoice(String? name) async {
    final applied = await _speech.setVoice(name);
    if (!applied || !mounted) return;
    _update(() => _s.readAloudVoice = name);
  }

  Future<void> _onReadAloudEngineChanged(ReadAloudEngineKind kind) async {
    _update(() => _s.readAloudEngine = kind);
    final neural = _readAloudVoices
        .where((voice) => voice.engine == ReadAloudEngineKind.neural)
        .toList();
    if (kind == ReadAloudEngineKind.neural && neural.isNotEmpty) {
      final voice = neural.firstWhere(
        (candidate) => candidate.downloaded,
        orElse: () => neural.first,
      );
      await _setReadAloudVoice(voice.name);
    } else if (kind == ReadAloudEngineKind.system) {
      await _setReadAloudVoice(null);
    }
  }

  Future<List<ReadAloudVoice>> _downloadReadAloudVoice(String id) async {
    final ok = await _neuralTts.downloadVoice(id);
    final voices = await _loadReadAloudVoices();
    if (!ok && mounted) {
      BurrowToast.show(context, 'Could not download this voice');
    }
    return voices;
  }

  Future<void> _showReadAloudPopup() => showReadAloudPopup(
    context: context,
    settings: _s,
    voices: _readAloudVoices,
    onEngineChanged: _onReadAloudEngineChanged,
    onVoiceChanged: _setReadAloudVoice,
    onPitchChanged: (pitch) => setState(() => _s.readAloudPitch = pitch),
    onPitchChangeEnd: () => widget.library.saveSettings(),
    onDownloadVoice: _downloadReadAloudVoice,
  );

  String get _readAloudEngineLabel => switch (_s.readAloudEngine) {
    ReadAloudEngineKind.system => 'System',
    ReadAloudEngineKind.neural => 'Neural',
  };

  String get _readAloudVoiceLabel {
    final name = _s.readAloudVoice;
    if (name == null) return 'Device default';
    for (final voice in _readAloudVoices) {
      if (voice.name == name) return voice.label;
    }
    return name;
  }

  /// Prompts for the folder scope when the user selects Single folder.
  /// Source of truth: the picked folder is remembered in settings; cancelling
  /// the picker leaves the previous scan type in place.
  Future<void> _chooseScanFolder() async {
    final dir = await widget.pickFolder();
    if (dir == null || dir.isEmpty) {
      if (mounted) setState(() {}); // redraw with unchanged value
      return;
    }
    _update(() {
      _s.scanMode = ScanMode.folder;
      _s.scanFolder = dir;
    });
  }

  /// Builds the scan-type row.
  ///
  /// Below roughly a 1.35x text scale the dropdown fits beside the label as a
  /// [ListTile] trailing control. At larger accessibility scales its natural
  /// width plus the icon and label no longer fit on one row, and ListTile
  /// refuses a trailing widget that wide. In that case the dropdown moves to
  /// its own line so the label keeps its full size and every letter shows.
  Widget _scanTypeTile(ColorScheme scheme) {
    final stacked = MediaQuery.textScalerOf(context).scale(14) > 19;
    final subtitle = switch (_s.scanMode) {
      ScanMode.device => null,
      ScanMode.folder => Text(
        _s.scanFolder.isEmpty
            ? 'Scan a single folder you pick'
            : 'Scanning: ${_s.scanFolder.split('/').last}',
        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
      ),
    };
    final dropdown = DropdownMenu<ScanMode>(
      initialSelection: _s.scanMode,
      // No fixed width: the field sizes to its widest entry, so a large text
      // scale grows it instead of clipping the label.
      dropdownMenuEntries: [
        for (final m in ScanMode.values)
          DropdownMenuEntry(
            value: m,
            label: switch (m) {
              ScanMode.device => 'Full device',
              ScanMode.folder => 'Single folder',
            },
          ),
      ],
      onSelected: (v) {
        if (v == null) return;
        // Folder scope needs a folder: prompt immediately, keep the old mode
        // if the user cancels the picker.
        if (v == ScanMode.folder) {
          _chooseScanFolder();
        } else {
          _update(() => _s.scanMode = v);
        }
      },
    );

    if (!stacked) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          Icons.travel_explore_outlined,
          color: scheme.onSurfaceVariant,
        ),
        title: const Text('Scan type', softWrap: false),
        subtitle: subtitle,
        trailing: dropdown,
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.travel_explore_outlined,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 16),
              const Expanded(child: Text('Scan type', softWrap: false)),
            ],
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 40, top: 4),
              child: subtitle,
            ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 40),
            child: dropdown,
          ),
        ],
      ),
    );
  }

  Future<void> _startDictDownload() async {
    if (_dictDownloading) return;
    setState(() {
      _dictDownloading = true;
      _dictProgress = 0;
      _dictError = null;
    });

    try {
      await DictionaryService.instance.ensureReady(
        onProgress: (p) {
          if (mounted) setState(() => _dictProgress = p);
        },
        onStatus: (status) {
          if (mounted) setState(() => _dictStatus = status);
        },
      );
      if (mounted) {
        setState(() {
          _dictReady = true;
          _dictDownloading = false;
        });
      }
    } catch (e) {
      debugPrint('Dictionary download failed: $e');
      if (mounted) {
        setState(() {
          _dictDownloading = false;
          if (e is TimeoutException) {
            _dictError = 'Download timed out. Please check your connection.';
          } else if (e is HttpException) {
            _dictError = 'Download failed. Please try again later.';
          } else if (e is SocketException) {
            _dictError = 'No internet connection. Please check your network.';
          } else {
            _dictError = 'Something went wrong. Please try again.';
          }
        });
      }
    }
  }

  /// Width of the UI font dropdown for [label], capped so a long font name
  /// cannot crowd the rest of the settings row.
  double _fontDropdownWidth(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width + 72;
    painter.dispose();
    return width.clamp(96.0, 240.0);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scaleMin = ReaderSettings.uiTextScaleRange.$1;
    final scaleMax = ReaderSettings.uiTextScaleRange.$2;
    const scaleStep = ReaderSettings.uiTextScaleStep;
    final maxStep = ((scaleMax - scaleMin) / scaleStep).round();
    final currentStep = (((_s.uiTextScale - scaleMin) / scaleStep).round())
        .clamp(0, maxStep);
    double scaleAt(int step) => double.parse(
      (scaleMin + step * scaleStep).toStringAsFixed(2),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          _sectionHeader('General'),
          _ToggleRow(
            icon: Icons.screen_lock_portrait,
            label: 'Keep screen on',
            subtitle: 'Prevent display from sleeping while reading',
            value: _s.keepScreenOn,
            onChanged: (v) => _update(() => _s.keepScreenOn = v),
          ),
          _ToggleRow(
            icon: Icons.volume_up,
            label: 'Volume keys turn pages',
            subtitle: 'Use hardware volume buttons to flip pages',
            value: _s.volumeKeyTurns,
            onChanged: (v) => _update(() => _s.volumeKeyTurns = v),
          ),
          _ToggleRow(
            icon: Icons.history,
            label: 'Resume last book on launch',
            subtitle: 'Open the most recent unfinished book when Burrow starts',
            value: _s.autoResumeOnRelaunch,
            onChanged: (v) => _update(() => _s.autoResumeOnRelaunch = v),
          ),
          const SizedBox(height: 24),
          _sectionHeader('Appearance'),
          const SizedBox(height: 12),
          _ThemeGrid(
            selected: _s.appThemeMode,
            onSelect: (mode) => _update(() => _s.appThemeMode = mode),
          ),
          const SizedBox(height: 20),
          // Font family picker.
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.font_download_outlined,
              color: scheme.onSurfaceVariant,
            ),
            title: const Text('Font', softWrap: false),
            trailing: Builder(
              builder: (context) {
                final selectedFamily =
                    _s.uiFontFamily ?? _defaultUiFontOption;
                final selectedLabel = kUiFonts
                    .firstWhere(
                      (f) =>
                          (f.family ?? _defaultUiFontOption) == selectedFamily,
                      orElse: () => kUiFonts.first,
                    )
                    .label;
                return DropdownMenu<String>(
                  initialSelection: selectedFamily,
                  width: _fontDropdownWidth(context, selectedLabel),
                  dropdownMenuEntries: [
                    for (final f in kUiFonts)
                      DropdownMenuEntry(
                        value: f.family ?? _defaultUiFontOption,
                        label: f.label,
                      ),
                  ],
                  onSelected: (v) {
                    if (v == null) return;
                    _update(
                      () => _s.uiFontFamily = v == _defaultUiFontOption
                          ? null
                          : v,
                    );
                  },
                );
              },
            ),
          ),
          // Text scale stepper.
          Row(
            children: [
              Icon(Icons.text_increase, color: scheme.onSurfaceVariant),
              const SizedBox(width: 16),
              const Expanded(child: Text('Text size')),
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                iconSize: 20,
                tooltip: 'Decrease text size',
                constraints: const BoxConstraints(
                  minWidth: kMinTouchTarget,
                  minHeight: kMinTouchTarget,
                ),
                onPressed: currentStep > 0
                    ? () => _update(() {
                        _s.uiTextScale = scaleAt(currentStep - 1);
                      })
                    : null,
              ),
              // A minimum width keeps the stepper from shifting between 2 and
              // 3 digit values, but the label may grow: a fixed 44px box
              // wrapped "100%" onto two lines at large accessibility scales.
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    '${(_s.uiTextScale * 100).round()}%',
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                iconSize: 20,
                tooltip: 'Increase text size',
                constraints: const BoxConstraints(
                  minWidth: kMinTouchTarget,
                  minHeight: kMinTouchTarget,
                ),
                onPressed: currentStep < maxStep
                    ? () => _update(() {
                        _s.uiTextScale = scaleAt(currentStep + 1);
                      })
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 24),
          _sectionHeader('Library'),
          _scanTypeTile(scheme),
          const SizedBox(height: 24),
          _sectionHeader('Dictionary'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.translate, color: scheme.onSurfaceVariant),
            title: const Text('Dictionary'),
            subtitle: Text(
              _defaultDictionarySubtitle,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await DictionaryRouter.resolve(
                context,
                library: widget.library,
                theme: widget.library.settings.colors,
              );
              setState(() {});
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.book_outlined, color: scheme.onSurfaceVariant),
            title: const Text('Offline dictionary'),
            subtitle: _dictReady
                ? Text(
                    'Downloaded',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                : _dictDownloading
                ? Text(
                    _dictStatus.isNotEmpty
                        ? _dictStatus
                        : _dictProgress > 0
                        ? 'Downloading… ${(_dictProgress * 100).toStringAsFixed(0)}%'
                        : 'Connecting…',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                : Text(
                    'Tap to download (~50 MB)',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
            trailing: _dictDownloading
                ? SizedBox(
                    width: 48,
                    child: Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          value: _dictProgress > 0 ? _dictProgress : null,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  )
                : _dictReady
                ? Icon(Icons.check_circle, color: scheme.primary)
                : _dictError != null
                ? IconButton(
                    icon: Icon(Icons.refresh, color: scheme.error),
                    onPressed: _startDictDownload,
                  )
                : Icon(Icons.download, color: scheme.onSurfaceVariant),
            onTap: _dictDownloading
                ? null
                : _dictReady
                ? null
                : _startDictDownload,
          ),
          if (_dictDownloading && _dictProgress > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: BurrowLinearProgressIndicator(
                value: _dictProgress,
                height: 10,
                trackColor: scheme.surfaceContainerHighest,
                color: scheme.primary,
                semanticsLabel: 'Dictionary download',
              ),
            ),
          if (_dictError != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _dictError!,
                style: TextStyle(fontSize: 12, color: scheme.error),
              ),
            ),
          if (Features.readAloud) ...[
            const SizedBox(height: 24),
            _sectionHeader('Read aloud'),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.volume_up, color: scheme.onSurfaceVariant),
              title: const Text('Voice', softWrap: false),
              subtitle: Text(
                '$_readAloudEngineLabel · $_readAloudVoiceLabel',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: _showReadAloudPopup,
            ),
          ],
          const SizedBox(height: 24),
          _sectionHeader('Data'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.backup_outlined,
              color: scheme.onSurfaceVariant,
            ),
            title: const Text('Back up library'),
            subtitle: const Text('Save the catalogue and progress to a file'),
            trailing: _backingUp
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: M3LoadingIndicator(size: 18),
                  )
                : Icon(
                    Icons.chevron_right_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
            onTap: _backingUp ? null : _backUpLibrary,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.restore_rounded,
              color: scheme.onSurfaceVariant,
            ),
            title: const Text('Restore from backup'),
            subtitle: const Text('Merge a backup file into this library'),
            trailing: _restoring
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: M3LoadingIndicator(size: 18),
                  )
                : Icon(
                    Icons.chevron_right_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
            onTap: _restoring ? null : _restoreFromBackup,
          ),
          const SizedBox(height: 24),
          _sectionHeader('About'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.info_outline, color: scheme.onSurfaceVariant),
            title: const Text('Version'),
            trailing: Text(
              _version,
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.book_outlined, color: scheme.onSurfaceVariant),
            title: const Text('Licenses'),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'Burrow',
              applicationVersion: _version,
              applicationLegalese:
                  'Dictionary data © Wiktionary contributors '
                  '(CC BY-SA 4.0 / GNU FDL)\n'
                  'Extracted with wiktextract — kaikki.org',
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String label) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
          color: scheme.primary,
        ),
      ),
    );
  }
}

class _ThemeGrid extends StatelessWidget {
  const _ThemeGrid({required this.selected, required this.onSelect});

  final AppThemeMode selected;
  final ValueChanged<AppThemeMode> onSelect;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: _themeCard(context, AppThemeMode.light)),
        const SizedBox(width: 12),
        Expanded(child: _themeCard(context, AppThemeMode.dark)),
        const SizedBox(width: 12),
        Expanded(child: _themeCard(context, AppThemeMode.oled)),
      ],
    );
  }

  Widget _themeCard(BuildContext context, AppThemeMode mode) {
    final scheme = Theme.of(context).colorScheme;
    final isSel = selected == mode;
    final preview = switch (mode) {
      AppThemeMode.light => const Color(0xFFFAFAF7),
      AppThemeMode.dark => const Color(0xFF121212),
      AppThemeMode.oled => const Color(0xFF000000),
    };
    final label = switch (mode) {
      AppThemeMode.light => 'Light',
      AppThemeMode.dark => 'Dark',
      AppThemeMode.oled => 'OLED',
    };
    final icon = switch (mode) {
      AppThemeMode.light => Icons.light_mode_outlined,
      AppThemeMode.dark => Icons.dark_mode_outlined,
      AppThemeMode.oled => Icons.lens_blur_outlined,
    };
    final onPreview = switch (mode) {
      AppThemeMode.light => const Color(0xFF1A1A1A),
      _ => const Color(0xFFE6E6E1),
    };
    return Semantics(
      button: true,
      selected: isSel,
      label: '$label theme',
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: Burrow.r(Burrow.shapeMd)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onSelect(mode),
          child: AnimatedContainer(
            duration: motionDuration(context, MotionTokens.standard),
            curve: Easing.emphasizedDecelerate,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: Burrow.r(Burrow.shapeMd),
            ),
            child: Column(
              children: [
                AnimatedScale(
                  scale: isSel ? 1.06 : 1,
                  duration: motionDuration(context, MotionTokens.standard),
                  curve: Curves.easeOutBack,
                  child: Container(
                    height: 72,
                    decoration: BoxDecoration(
                      color: preview,
                      borderRadius: Burrow.r(12),
                    ),
                    child: Stack(
                      children: [
                        Center(
                          child: Icon(
                            icon,
                            size: 28,
                            color: onPreview.withValues(alpha: 0.6),
                          ),
                        ),
                        if (isSel)
                          Positioned(
                            top: 6,
                            right: 6,
                            child: Icon(
                              Icons.check_circle,
                              size: 20,
                              color: scheme.primary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: scheme.onSurfaceVariant),
      title: Text(label),
      subtitle: Text(
        subtitle,
        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
      ),
      trailing: Switch(value: value, onChanged: onChanged),
    );
  }
}
