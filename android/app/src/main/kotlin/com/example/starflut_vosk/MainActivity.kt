package com.example.starflut_vosk

import android.Manifest
import android.content.pm.PackageManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.vosk.Model
import org.vosk.Recognizer
import org.vosk.android.RecognitionListener
import org.vosk.android.SpeechService
import java.io.File
import java.io.IOException
import org.json.JSONObject
import android.os.Handler
import android.os.Looper

class MainActivity: FlutterActivity() {
    private val CHANNEL = "python_channel"
    private val PERMISSIONS_REQUEST_RECORD_AUDIO = 1
    
    private var model: Model? = null
    private var speechService: SpeechService? = null
    private var methodChannel: MethodChannel? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "runPython" -> {
                    val path = call.argument<String>("path")
                    if (path != null) {
                        transcribeAudio(path, result)
                    } else {
                        result.error("INVALID_ARGUMENT", "Path is required", null)
                    }
                }
                "checkPermissions" -> {
                    checkPermissions()
                    result.success(null)
                }
                "initVosk" -> {
                    val modelPath = call.argument<String>("modelPath")
                    if (modelPath != null) {
                        initModelAsync(modelPath, result)
                    } else {
                        result.error("INVALID_ARGUMENT", "Model path is required", null)
                    }
                }
                "startRecognition" -> {
                    startRecognition(result)
                }
                "stopRecognition" -> {
                    stopRecognition(result)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
        
        checkPermissions()
    }

    private fun checkPermissions() {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) 
            != PackageManager.PERMISSION_GRANTED) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.RECORD_AUDIO),
                PERMISSIONS_REQUEST_RECORD_AUDIO
            )
        }
    }

    private fun initModelAsync(modelPath: String, result: MethodChannel.Result) {
        android.util.Log.d("VoskInit", "Starting model initialization: $modelPath")
        
        Thread {
            try {
                // Load from external storage where the model was downloaded
                val modelDir = File(getExternalFilesDir(null), modelPath)
                
                android.util.Log.d("VoskInit", "Looking for model at: ${modelDir.absolutePath}")
                
                if (!modelDir.exists()) {
                    mainHandler.post {
                        result.error("MODEL_ERROR", "Model directory not found at: ${modelDir.absolutePath}", null)
                    }
                    return@Thread
                }
                
                // Check if essential files exist
                val amDir = File(modelDir, "am/final.mdl")
                if (!amDir.exists()) {
                    mainHandler.post {
                        result.error("MODEL_ERROR", "Model files incomplete. Missing: am/final.mdl", null)
                    }
                    return@Thread
                }
                
                android.util.Log.d("VoskInit", "Model found, loading from: ${modelDir.absolutePath}")
                
                // Load model directly from the path
                model = Model(modelDir.absolutePath)
                
                android.util.Log.d("VoskInit", "Model loaded successfully!")
                mainHandler.post {
                    result.success("Model initialized successfully")
                }
                
            } catch (e: Exception) {
                android.util.Log.e("VoskInit", "Init exception: ${e.message}")
                e.printStackTrace()
                mainHandler.post {
                    result.error("MODEL_ERROR", "Failed to load model: ${e.message}", null)
                }
            }
        }.start()
    }

    private fun transcribeAudio(audioPath: String, result: MethodChannel.Result) {
        if (model == null) {
            result.error("MODEL_NOT_INITIALIZED", "Initialize model first", null)
            return
        }

        Thread {
            try {
                val recognizer = Recognizer(model, 16000.0f)
                val audioFile = File(audioPath)
                
                if (!audioFile.exists()) {
                    mainHandler.post {
                        result.error("FILE_NOT_FOUND", "Audio file not found: $audioPath", null)
                    }
                    return@Thread
                }

                android.util.Log.d("VoskTranscribe", "Processing audio file: $audioPath")
                android.util.Log.d("VoskTranscribe", "File size: ${audioFile.length()} bytes")
                
                val audioData = audioFile.readBytes()
                var offset = 0
                val chunkSize = 4000
                val transcription = StringBuilder()
                
                while (offset < audioData.size) {
                    val end = minOf(offset + chunkSize, audioData.size)
                    val chunk = audioData.copyOfRange(offset, end)
                    
                    if (recognizer.acceptWaveForm(chunk, chunk.size)) {
                        val resultJson = recognizer.result
                        val jsonObject = JSONObject(resultJson)
                        if (jsonObject.has("text")) {
                            val text = jsonObject.getString("text")
                            if (text.isNotEmpty()) {
                                transcription.append(text).append(" ")
                                android.util.Log.d("VoskTranscribe", "Partial: $text")
                            }
                        }
                    }
                    offset = end
                }
                
                val finalResult = recognizer.finalResult
                val jsonObject = JSONObject(finalResult)
                if (jsonObject.has("text")) {
                    val text = jsonObject.getString("text")
                    if (text.isNotEmpty()) {
                        transcription.append(text)
                        android.util.Log.d("VoskTranscribe", "Final: $text")
                    }
                }
                
                val finalText = transcription.toString().trim()
                android.util.Log.d("VoskTranscribe", "Complete transcription: $finalText")
                
                mainHandler.post {
                    result.success(finalText)
                }
            } catch (e: Exception) {
                android.util.Log.e("VoskTranscribe", "Transcription error: ${e.message}")
                e.printStackTrace()
                mainHandler.post {
                    result.error("TRANSCRIPTION_ERROR", e.message, null)
                }
            }
        }.start()
    }

    private fun startRecognition(result: MethodChannel.Result) {
        if (model == null) {
            result.error("MODEL_NOT_INITIALIZED", "Initialize model first", null)
            return
        }

        try {
            val recognizer = Recognizer(model, 16000.0f)
            speechService = SpeechService(recognizer, 16000.0f)
            
            speechService?.startListening(object : RecognitionListener {
                override fun onPartialResult(hypothesis: String?) {
                    methodChannel?.invokeMethod("onPartialResult", hypothesis)
                }

                override fun onResult(hypothesis: String?) {
                    methodChannel?.invokeMethod("onResult", hypothesis)
                }

                override fun onFinalResult(hypothesis: String?) {
                    methodChannel?.invokeMethod("onFinalResult", hypothesis)
                }

                override fun onError(exception: Exception?) {
                    methodChannel?.invokeMethod("onError", exception?.message)
                }

                override fun onTimeout() {
                    methodChannel?.invokeMethod("onTimeout", null)
                }
            })
            
            result.success("Recognition started")
        } catch (e: IOException) {
            result.error("RECOGNITION_ERROR", e.message, null)
        }
    }

    private fun stopRecognition(result: MethodChannel.Result) {
        speechService?.stop()
        speechService?.shutdown()
        speechService = null
        result.success("Recognition stopped")
    }

    override fun onDestroy() {
        super.onDestroy()
        speechService?.stop()
        speechService?.shutdown()
    }
}