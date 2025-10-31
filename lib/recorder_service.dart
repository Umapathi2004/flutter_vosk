import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'python_bridge.dart';

class RecorderService {
  final recorder = AudioRecorder();
  bool _isRecording = false;
  String? _currentFilePath;

  bool get isRecording => _isRecording;

  Future<bool> startRecording() async {
    if (_isRecording) {
      return false;
    }

    try {
      if (!await recorder.hasPermission()) {
        return false;
      }

      final dir = await getApplicationDocumentsDirectory();
      _currentFilePath = '${dir.path}/recording_${DateTime.now().millisecondsSinceEpoch}.wav';

      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: _currentFilePath!,
      );

      _isRecording = true;
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<String?> stopRecording() async {
    if (!_isRecording) {
      return null;
    }

    try {
      await recorder.stop();
      _isRecording = false;
      return _currentFilePath;
    } catch (e) {
      _isRecording = false;
      return null;
    }
  }

  Future<String> transcribeRecording(String filePath) async {
    try {
      final text = await PythonBridge.transcribeAudio(filePath);
      return text;
    } catch (e) {
      return "Error: $e";
    }
  }

  void dispose() {
    recorder.dispose();
  }
}