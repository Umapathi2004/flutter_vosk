import 'package:flutter/material.dart';
import 'recorder_service.dart';
import 'python_bridge.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Vosk Speech-to-Text',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const SpeechToTextScreen(),
    );
  }
}

class SpeechToTextScreen extends StatefulWidget {
  const SpeechToTextScreen({super.key});

  @override
  State<SpeechToTextScreen> createState() => _SpeechToTextScreenState();
}

class _SpeechToTextScreenState extends State<SpeechToTextScreen> {
  final recorder = RecorderService();
  
  bool isInitializing = false;
  bool isTranscribing = false;
  String recognizedText = "Select a model and press 'Load Model' to begin";
  String progressText = "";
  String? recordingPath;
  
  VoskModel? selectedModel;
  bool get isModelLoaded => PythonBridge.isModelInitialized;
  bool get isRecording => recorder.isRecording;

  @override
  void initState() {
    super.initState();
    // Set default model
    selectedModel = PythonBridge.availableModels[0];
  }

  @override
  void dispose() {
    recorder.dispose();
    super.dispose();
  }

  Future<void> _loadModel() async {
    if (selectedModel == null) return;

    setState(() {
      isInitializing = true;
      recognizedText = "Loading ${selectedModel!.displayName}...";
      progressText = "This may take a minute on first use";
    });

    try {
      await PythonBridge.initializeModel(
        selectedModel!.name,
        onProgress: (progress) {
          setState(() {
            progressText = progress;
          });
        },
      );

      setState(() {
        isInitializing = false;
        recognizedText = "Model loaded! Press to start recording";
        progressText = "";
      });
    } catch (e) {
      setState(() {
        isInitializing = false;
        recognizedText = " Failed to load model:\n$e";
        progressText = "";
      });
    }
  }

  Future<void> _startRecording() async {
    if (!isModelLoaded) {
      setState(() {
        recognizedText = " Please load a model first";
      });
      return;
    }

    final success = await recorder.startRecording();
    if (success) {
      setState(() {
        recognizedText = " Recording... Press to stop";
      });
    } else {
      setState(() {
        recognizedText = "Failed to start recording. Check microphone permissions.";
      });
    }
  }

  Future<void> _stopRecording() async {
    setState(() {
      recognizedText = "Stopping recording...";
    });

    recordingPath = await recorder.stopRecording();

    if (recordingPath != null) {
      await _transcribe(recordingPath!);
    } else {
      setState(() {
        recognizedText = "Failed to save recording";
      });
    }
  }

  Future<void> _transcribe(String audioPath) async {
    setState(() {
      isTranscribing = true;
      recognizedText = "Transcribing...";
    });

    final text = await recorder.transcribeRecording(audioPath);

    setState(() {
      isTranscribing = false;
      recognizedText = text.isNotEmpty
          ? "Transcription:\n\n$text"
          : "No speech detected. Try recording again.";
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Vosk Speech Recognition'),
        centerTitle: true,
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Model Selection Card
            Card(
              elevation: 4,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Select Model',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<VoskModel>(
                      value: selectedModel,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      items: PythonBridge.availableModels.map((model) {
                        return DropdownMenuItem(
                          value: model,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                model.displayName,
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              Text(
                                model.description,
                                style: const TextStyle(fontSize: 12, color: Colors.grey),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                      onChanged: isInitializing || isRecording
                          ? null
                          : (VoskModel? newValue) {
                              setState(() {
                                selectedModel = newValue;
                              });
                            },
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: isInitializing || isRecording ? null : _loadModel,
                        icon: const Icon(Icons.download),
                        label: Text(isInitializing ? 'Loading...' : 'Load Model'),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                    if (isModelLoaded && PythonBridge.currentModelName != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8.0),
                        child: Row(
                          children: [
                            const Icon(Icons.check_circle, color: Colors.green, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Loaded: ${PythonBridge.availableModels.firstWhere((m) => m.name == PythonBridge.currentModelName).displayName}',
                                style: const TextStyle(color: Colors.green, fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            
            const SizedBox(height: 20),

            // Progress Indicator
            if (isInitializing) ...[
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 12),
            ],

            // Progress Text
            if (progressText.isNotEmpty)
              Center(
                child: Text(
                  progressText,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.blue, fontSize: 14),
                ),
              ),

            const SizedBox(height: 20),

            // Recording Controls
            Card(
              elevation: 4,
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  children: [
                    Icon(
                      isRecording ? Icons.mic : Icons.mic_none,
                      size: 80,
                      color: isRecording ? Colors.red : (isModelLoaded ? Colors.blue : Colors.grey),
                    ),
                    const SizedBox(height: 20),
                    
                    // Start/Stop Button
                    if (isModelLoaded && !isTranscribing)
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: isRecording ? _stopRecording : _startRecording,
                          icon: Icon(isRecording ? Icons.stop : Icons.mic),
                          label: Text(
                            isRecording ? 'Stop Recording' : 'Start Recording',
                            style: const TextStyle(fontSize: 18),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isRecording ? Colors.red : Colors.blue,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),

                    if (isTranscribing)
                      const Column(
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Transcribing...'),
                        ],
                      ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            // Transcription Result
            Card(
              elevation: 4,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16.0),
                constraints: const BoxConstraints(minHeight: 150),
                child: SelectableText(
                  recognizedText,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}