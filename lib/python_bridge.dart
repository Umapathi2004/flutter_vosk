import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';

class VoskModel {
  final String name;
  final String displayName;
  final String url;
  final String description;
  final bool bundled; // New field

  VoskModel({
    required this.name,
    required this.displayName,
    required this.url,
    required this.description,
    this.bundled = false,
  });
}

class PythonBridge {
  static const platform = MethodChannel('python_channel');
  static bool _isModelInitialized = false;
  static String? _currentModelName;

  // Available models
  static final List<VoskModel> availableModels = [
    VoskModel(
      name: 'vosk-model-small-en-us-0.15',
      displayName: 'English (US) - Small',
      url: 'https://alphacephei.com/vosk/models/vosk-model-small-en-us-0.15.zip',
      description: '40MB - Fast, good accuracy',
      bundled: true, // Set to true if included in assets
    ),
    VoskModel(
      name: 'vosk-model-small-en-in-0.4',
      displayName: 'English (India) - Small',
      url: 'https://alphacephei.com/vosk/models/vosk-model-small-en-in-0.4.zip',
      description: '31MB - Indian accent',
      bundled: true, // Set to true if included in assets
    ),
    VoskModel(
      name: 'vosk-model-en-in-0.5',
      displayName: 'English (India) - Large',
      url: 'https://alphacephei.com/vosk/models/vosk-model-en-in-0.5.zip',
      description: '1GB - Best accuracy for Indian accent',
      bundled: false, // Too large to bundle
    ),
  ];

  static Future<void> initializeModel(String modelName, {Function(String)? onProgress}) async {
    if (_currentModelName != null && _currentModelName != modelName) {
      _isModelInitialized = false;
      print('🔄 Switching model from $_currentModelName to $modelName');
    }

    if (_isModelInitialized && _currentModelName == modelName) {
      print('✅ Model $modelName already initialized');
      return;
    }

    try {
      final model = availableModels.firstWhere((m) => m.name == modelName);
      final appDir = await getExternalStorageDirectory();
      if (appDir == null) {
        throw Exception('Cannot access storage directory');
      }

      final modelDir = Directory('${appDir.path}/$modelName');
      final modelCheckFile = File('${modelDir.path}/am/final.mdl');

      // Check if model exists
      if (!await modelCheckFile.exists()) {
        if (model.bundled) {
          // Extract from assets
          onProgress?.call('📦 Extracting ${model.displayName} from app...');
          print('📦 Extracting bundled model: $modelName');
          await extractBundledModel(modelName, appDir.path, onProgress: onProgress);
        } else {
          // Download from internet
          onProgress?.call('📥 Downloading ${model.displayName}...');
          print('📥 Downloading ${model.displayName}...');
          await downloadAndExtractModel(model, appDir.path, onProgress: onProgress);
        }
      } else {
        print('✅ Model already available: $modelName');
        onProgress?.call('✅ Model found, loading...');
      }

      // Initialize with native code
      onProgress?.call('🔄 Initializing model...');
      final String result = await platform.invokeMethod(
        'initVosk',
        {'modelPath': modelName},
      );
      
      _isModelInitialized = true;
      _currentModelName = modelName;
      print('✅ $result');
      onProgress?.call('✅ Ready to use!');
    } on PlatformException catch (e) {
      print("❌ Failed to initialize model: ${e.message}");
      throw Exception('Model initialization failed: ${e.message}');
    } catch (e) {
      print("❌ Error: $e");
      throw Exception('Error: $e');
    }
  }

  static Future<void> extractBundledModel(
    String modelName,
    String targetPath,
    {Function(String)? onProgress}
  ) async {
    try {
      print('📦 Extracting bundled model: $modelName');
      onProgress?.call('📦 Extracting model from app...');

      final modelDir = Directory('$targetPath/$modelName');
      if (await modelDir.exists()) {
        print('✅ Model already extracted');
        return;
      }

      await modelDir.create(recursive: true);

      // Copy all files from assets
      await _copyAssetFolder(modelName, modelDir.path, onProgress: onProgress);

      print('✅ Model extracted successfully');
      onProgress?.call('✅ Model extracted!');
    } catch (e) {
      print('❌ Extract error: $e');
      throw Exception('Failed to extract bundled model: $e');
    }
  }

  static Future<void> _copyAssetFolder(
    String assetPath,
    String targetPath,
    {Function(String)? onProgress}
  ) async {
    try {
      final manifestContent = await rootBundle.loadString('AssetManifest.json');
      final Map<String, dynamic> manifestMap = 
          Map<String, dynamic>.from(
              (await compute(_parseJson, manifestContent)) as Map
          );

      final assetsList = manifestMap.keys
          .where((String key) => key.startsWith(assetPath))
          .toList();

      int count = 0;
      for (String assetKey in assetsList) {
        final byteData = await rootBundle.load(assetKey);
        final file = File('$targetPath/${assetKey.substring(assetPath.length + 1)}');
        await file.create(recursive: true);
        await file.writeAsBytes(byteData.buffer.asUint8List());
        
        count++;
        if (count % 20 == 0) {
          print('Copied $count files...');
          onProgress?.call('📦 Copied $count files...');
        }
      }

      print('✅ Copied $count files total');
    } catch (e) {
      print('❌ Copy error: $e');
      throw e;
    }
  }

  static dynamic _parseJson(String jsonString) {
    return jsonString; // Just return for now, parse in main isolate
  }

  static Future<void> downloadAndExtractModel(
    VoskModel model, 
    String basePath, 
    {Function(String)? onProgress}
  ) async {
    try {
      onProgress?.call('📡 Connecting to server...');
      print('📡 Downloading from: ${model.url}');
      
      final response = await http.get(Uri.parse(model.url));
      
      if (response.statusCode != 200) {
        throw Exception('Failed to download model: HTTP ${response.statusCode}');
      }

      final sizeInMB = (response.bodyBytes.length / (1024 * 1024)).toStringAsFixed(1);
      print('✅ Download complete ($sizeInMB MB)');
      onProgress?.call('📦 Extracting model files...');

      final zipFile = File('$basePath/${model.name}.zip');
      await zipFile.writeAsBytes(response.bodyBytes);
      print('💾 Saved to: ${zipFile.path}');

      print('📦 Extracting...');
      final bytes = await zipFile.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);

      int fileCount = 0;
      for (final file in archive) {
        final filename = '$basePath/${file.name}';
        if (file.isFile) {
          final outFile = File(filename);
          await outFile.create(recursive: true);
          await outFile.writeAsBytes(file.content as List<int>);
          fileCount++;
          if (fileCount % 50 == 0) {
            print('Extracted $fileCount files...');
            onProgress?.call('📦 Extracted $fileCount files...');
          }
        } else {
          await Directory(filename).create(recursive: true);
        }
      }

      print('✅ Extracted $fileCount files');
      await zipFile.delete();
      print('🧹 Cleaned up temporary files');
      onProgress?.call('✅ Model extracted successfully!');
      
    } catch (e) {
      print('❌ Download/Extract error: $e');
      throw Exception('Failed to download model: $e');
    }
  }

  static Future<String> transcribeAudio(String audioPath) async {
    try {
      if (!_isModelInitialized) {
        throw Exception('Model not initialized. Please select and load a model first.');
      }

      final String result = await platform.invokeMethod(
        'runPython',
        {'path': audioPath},
      );
      return result;
    } on PlatformException catch (e) {
      print("❌ Failed to run transcription: ${e.message}");
      return "Error: ${e.message}";
    }
  }

  static bool get isModelInitialized => _isModelInitialized;
  static String? get currentModelName => _currentModelName;
}