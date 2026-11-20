package com.paulchukwuemeka.burrow

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder
import android.speech.tts.TextToSpeech
import com.paulchukwuemeka.burrow.tts.EngineKind
import com.paulchukwuemeka.burrow.tts.NeuralSpeech
import com.paulchukwuemeka.burrow.tts.TtsFrontend
import java.util.Locale

/** Owns speech outside the activity so Android may keep it running while the
 * reader is backgrounded or the screen is off. Flutter receives completions
 * through [ACTION_EVENT], which MainActivity forwards over its channel. */
class ReadAloudService : Service() {
    private var tts: TextToSpeech? = null
    private var ready = false
    private var pending: Intent? = null
    private var lastSpeech: Intent? = null
    private var bookTitle = "Burrow"
    private var bookAuthor = ""
    private var chapterTitle = ""
    private var coverArt: Bitmap? = null
    private lateinit var audioManager: AudioManager
    private var focusRequest: AudioFocusRequest? = null
    private var legacyFocusListener: AudioManager.OnAudioFocusChangeListener? = null
    private lateinit var mediaSession: MediaSession
    private var neural: NeuralSpeech? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        mediaSession = MediaSession(this, "BurrowReadAloud").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onStop() = finishPlayback(notifyFlutter = true)
                override fun onPause() = pausePlayback(notifyFlutter = true)
                override fun onPlay() = resumePlayback()
                override fun onSkipToNext() = requestSkip(1)
                override fun onSkipToPrevious() = requestSkip(-1)
            })
            isActive = true
        }
        updatePlaybackState(PlaybackState.STATE_NONE)
        TtsFrontend.initialize(this)
        neural = NeuralSpeech(
            context = this,
            onDone = { id -> event("utteranceCompleted", id) },
            onError = { id -> event("utteranceError", id) },
            onEngineChanged = { engine -> event("engineChanged", engine.name.lowercase()) },
        )
        tts = TextToSpeech(this) { status ->
            ready = status == TextToSpeech.SUCCESS
            if (ready) {
                tts?.language = Locale.getDefault()
                tts?.setOnUtteranceProgressListener(object : android.speech.tts.UtteranceProgressListener() {
                    override fun onStart(utteranceId: String) = Unit
                    override fun onDone(utteranceId: String) = event("utteranceCompleted", utteranceId)
                    @Deprecated("Deprecated in Java")
                    override fun onError(utteranceId: String) = event("utteranceError", utteranceId)
                    override fun onError(utteranceId: String, errorCode: Int) = event("utteranceError", utteranceId)
                })
                pending?.let { pendingIntent ->
                    pending = null
                    if (isNeuralRequest(pendingIntent)) speak(pendingIntent)
                }
            } else {
                // No usable TTS engine: tell Flutter so the reader can say
                // so instead of failing silently, then tear everything down.
                // A neural request does not need the system engine at all.
                val neuralPending = pending?.takeIf { isNeuralRequest(it) }
                if (neuralPending != null) {
                    pending = null
                    speak(neuralPending)
                } else {
                    pending?.getStringExtra(EXTRA_ID)?.let { id ->
                        event("ttsUnavailable", id)
                    }
                    pending = null
                    stopPlayback(notifyFlutter = false)
                }
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_SPEAK -> {
                // startForegroundService must be promoted promptly, including
                // while the TTS engine is still initializing on a cold start.
                startForeground(NOTIFICATION_ID, notification())
                if (ready || isNeuralRequest(intent)) speak(intent) else pending = intent
            }
            ACTION_STOP -> {
                // A startForegroundService-launched stop must still call
                // startForeground before tearing down, even though this
                // immediately removes the notification again.
                startForeground(NOTIFICATION_ID, notification())
                stopPlayback(
                    notifyFlutter = intent.getBooleanExtra(EXTRA_NOTIFY, true),
                )
            }
            ACTION_PAUSE -> pausePlayback(
                notifyFlutter = intent.getBooleanExtra(EXTRA_NOTIFY, true),
            )
            ACTION_RESUME -> resumePlayback()
            ACTION_NEXT -> requestSkip(1)
            ACTION_PREVIOUS -> requestSkip(-1)
        }
        return START_NOT_STICKY
    }

    private fun speak(intent: Intent) {
        val text = intent.getStringExtra(EXTRA_TEXT) ?: return
        val id = intent.getStringExtra(EXTRA_ID) ?: return
        lastSpeech = Intent(intent)
        bookTitle = intent.getStringExtra(EXTRA_TITLE) ?: bookTitle
        bookAuthor = intent.getStringExtra(EXTRA_AUTHOR) ?: bookAuthor
        chapterTitle = intent.getStringExtra(EXTRA_CHAPTER) ?: chapterTitle
        intent.getStringExtra(EXTRA_COVER_PATH)?.let { coverArt = decodeCover(it) }
        updateMetadata()
        tts?.setSpeechRate(intent.getFloatExtra(EXTRA_RATE, 1f))
        tts?.setPitch(intent.getFloatExtra(EXTRA_PITCH, 1f))
        val voiceName = intent.getStringExtra(EXTRA_VOICE)
        if (voiceName != null) {
            tts?.voices?.firstOrNull { it.name == voiceName }?.let { tts?.voice = it }
        } else {
            tts?.language = Locale.getDefault()
        }
        // Reuse a live focus request (transient-loss pause) instead of
        // requesting again; a fresh request would register a second listener.
        if (focusRequest == null && !requestAudioFocus()) {
            event("utteranceError", id)
            finishPlayback(notifyFlutter = false)
            return
        }
        if (isNeuralRequest(intent)) {
            val requested = when (intent.getStringExtra(EXTRA_ENGINE)) {
                "paradee" -> EngineKind.PARADEE
                "piper" -> EngineKind.PIPER
                else -> null
            }
            neural?.speak(
                text = text,
                utteranceId = id,
                requested = requested,
                voiceId = intent.getStringExtra(EXTRA_VOICE_ID),
                rate = intent.getFloatExtra(EXTRA_RATE, 1f),
            )
            if (neural == null) event("utteranceError", id)
            updatePlaybackState(PlaybackState.STATE_PLAYING)
            notificationManager.notify(NOTIFICATION_ID, notification())
            return
        }
        if (tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, id) != TextToSpeech.SUCCESS) event("utteranceError", id)
        updatePlaybackState(PlaybackState.STATE_PLAYING)
        notificationManager.notify(NOTIFICATION_ID, notification())
    }

    /** Neural speech is requested by engine name or by a prefixed voice id. */
    private fun isNeuralRequest(intent: Intent): Boolean {
        when (intent.getStringExtra(EXTRA_ENGINE)) {
            "paradee", "piper" -> return true
            "system" -> return false
        }
        val voiceId = intent.getStringExtra(EXTRA_VOICE_ID)
        return voiceId?.startsWith("neural:") == true || voiceId?.startsWith("piper:") == true
    }

    private fun abandonFocus() {
        focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
        focusRequest = null
        // Pre-O path keeps only the legacy listener; abandon it the same way.
        legacyFocusListener?.let {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(it)
        }
        legacyFocusListener = null
    }

    private fun requestAudioFocus(): Boolean {
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANCE_ACCESSIBILITY)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        val listener = AudioManager.OnAudioFocusChangeListener { change ->
            when (change) {
                AudioManager.AUDIOFOCUS_LOSS ->
                    stopPlayback(notifyFlutter = true)
                // A phone call or assistant pause is a pause, not the end of
                // the session: keep the focus request so AUDIOFOCUS_GAIN can
                // resume where it stopped.
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT ->
                    pausePlayback(notifyFlutter = true, keepFocus = true)
                AudioManager.AUDIOFOCUS_GAIN ->
                    if (mediaSession.controller.playbackState?.state ==
                        PlaybackState.STATE_PAUSED
                    ) {
                        resumePlayback()
                    }
            }
        }
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                .setAudioAttributes(attributes)
                .setOnAudioFocusChangeListener(listener)
                .build()
            audioManager.requestAudioFocus(focusRequest!!) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            legacyFocusListener = listener
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(listener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
    }

    private fun stopPlayback(notifyFlutter: Boolean) {
        finishPlayback(notifyFlutter)
    }

    private fun pausePlayback(notifyFlutter: Boolean, keepFocus: Boolean = false) {
        neural?.pause()
        tts?.stop()
        if (!keepFocus) abandonFocus()
        updatePlaybackState(PlaybackState.STATE_PAUSED)
        notificationManager.notify(NOTIFICATION_ID, notification())
        if (notifyFlutter) event("playbackStopped", "")
    }

    private fun resumePlayback() {
        val speech = lastSpeech ?: return
        event("playbackResumed", "")
        if (isNeuralRequest(speech) && neural?.activeEngine != EngineKind.SYSTEM) {
            // PcmPlayer paused mid-buffer; resume it instead of re-synthesizing.
            neural?.resume()
        } else {
            speak(speech)
        }
    }

    private fun requestSkip(sentences: Int) {
        event("skipRequested", sentences.toString())
    }

    private fun finishPlayback(notifyFlutter: Boolean) {
        // A stop during TTS initialization must not let the init callback
        // speak the queued utterance afterwards.
        pending = null
        neural?.stop()
        tts?.stop()
        abandonFocus()
        updatePlaybackState(PlaybackState.STATE_STOPPED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        if (notifyFlutter) event("playbackStopped", "")
        stopSelf()
    }

    private fun notification(): Notification {
        val paused = mediaSession.controller.playbackState?.state == PlaybackState.STATE_PAUSED
        val control = PendingIntent.getService(
            this,
            1,
            Intent(this, ReadAloudService::class.java).setAction(
                if (paused) ACTION_RESUME else ACTION_PAUSE,
            ),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val previous = PendingIntent.getService(
            this, 2, Intent(this, ReadAloudService::class.java).setAction(ACTION_PREVIOUS),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val next = PendingIntent.getService(
            this, 3, Intent(this, ReadAloudService::class.java).setAction(ACTION_NEXT),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setLargeIcon(coverArt)
            .setContentIntent(openReaderIntent())
            .setContentTitle(bookTitle)
            .setContentText(
                listOf(bookAuthor, chapterTitle, if (paused) "Paused" else "Reading aloud")
                    .filter { it.isNotBlank() }
                    .joinToString(" · "),
            )
            .setOngoing(true)
            .apply {
                // While paused the skip actions would be dead (skipping is
                // wired to the playing queue), so show only Resume.
                if (paused) {
                    addAction(Notification.Action.Builder(
                        android.R.drawable.ic_media_play, "Resume", control,
                    ).build())
                } else {
                    addAction(Notification.Action.Builder(
                        android.R.drawable.ic_media_previous, "Previous sentence", previous,
                    ).build())
                    addAction(Notification.Action.Builder(
                        android.R.drawable.ic_media_pause, "Pause", control,
                    ).build())
                    addAction(Notification.Action.Builder(
                        android.R.drawable.ic_media_next, "Next sentence", next,
                    ).build())
                }
            }
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(mediaSession.sessionToken)
                    .setShowActionsInCompactView(
                        *(if (paused) intArrayOf(0) else intArrayOf(0, 1, 2)),
                    ),
            )
            .build()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            (getSystemService(NotificationManager::class.java)).createNotificationChannel(NotificationChannel(CHANNEL_ID, "Read aloud", NotificationManager.IMPORTANCE_LOW))
        }
    }
    private val notificationManager: NotificationManager
        get() = getSystemService(NotificationManager::class.java)
    private fun event(method: String, id: String) = sendBroadcast(Intent(ACTION_EVENT).setPackage(packageName).putExtra(EXTRA_EVENT, method).putExtra(EXTRA_ID, id))
    private fun updatePlaybackState(state: Int) {
        mediaSession.setPlaybackState(
            PlaybackState.Builder()
                .setActions(
                    PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
                        PlaybackState.ACTION_STOP or PlaybackState.ACTION_SKIP_TO_NEXT or
                        PlaybackState.ACTION_SKIP_TO_PREVIOUS,
                )
                .setState(state, PlaybackState.PLAYBACK_POSITION_UNKNOWN, 1f)
                .build(),
        )
    }
    private fun updateMetadata() {
        val builder = MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, bookTitle)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, bookAuthor)
                .putString(MediaMetadata.METADATA_KEY_ALBUM, chapterTitle)
        coverArt?.let { builder.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, it) }
        mediaSession.setMetadata(builder.build())
    }
    private fun decodeCover(path: String): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (bounds.outWidth / sample > 512 || bounds.outHeight / sample > 512) sample *= 2
        return BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
    }
    private fun openReaderIntent(): PendingIntent {
        val intent = packageManager.getLaunchIntentForPackage(packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            ?: Intent(this, MainActivity::class.java)
        return PendingIntent.getActivity(
            this, 4, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onDestroy() {
        neural?.close()
        neural = null
        tts?.stop()
        tts?.shutdown()
        mediaSession.release()
        super.onDestroy()
    }
    companion object {
        const val ACTION_SPEAK = "burrow.read_aloud.SPEAK"
        const val ACTION_STOP = "burrow.read_aloud.STOP"
        const val ACTION_PAUSE = "burrow.read_aloud.PAUSE"
        const val ACTION_RESUME = "burrow.read_aloud.RESUME"
        const val ACTION_NEXT = "burrow.read_aloud.NEXT"
        const val ACTION_PREVIOUS = "burrow.read_aloud.PREVIOUS"
        const val ACTION_EVENT = "burrow.read_aloud.EVENT"
        const val EXTRA_TEXT = "text"; const val EXTRA_ID = "id"; const val EXTRA_RATE = "rate"; const val EXTRA_PITCH = "pitch"; const val EXTRA_VOICE = "voice"; const val EXTRA_ENGINE = "engine"; const val EXTRA_VOICE_ID = "voiceId"; const val EXTRA_EVENT = "event"; const val EXTRA_NOTIFY = "notify"; const val EXTRA_TITLE = "title"; const val EXTRA_AUTHOR = "author"; const val EXTRA_CHAPTER = "chapter"; const val EXTRA_COVER_PATH = "coverPath"
        const val CHANNEL_ID = "burrow_read_aloud"; const val NOTIFICATION_ID = 117
    }
}
