import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

enum PhotoSource { camera, gallery }

/// Takes or chooses a photo and keeps a copy in the app's own folder.
/// Returns the saved file's path, or null when the person cancels.
abstract class PhotoPicker {
  Future<String?> pick(PhotoSource source);
}

class ImagePickerPhotoPicker implements PhotoPicker {
  final _picker = ImagePicker();

  @override
  Future<String?> pick(PhotoSource source) async {
    final picked = await _picker.pickImage(
      source: source == PhotoSource.camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1200,
      imageQuality: 82,
    );
    if (picked == null) return null;
    final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'wishlist'));
    await dir.create(recursive: true);
    final ext = p.extension(picked.path).isEmpty ? '.jpg' : p.extension(picked.path);
    final target = p.join(dir.path, '${const Uuid().v4()}$ext');
    await File(picked.path).copy(target);
    return target;
  }
}

final photoPickerProvider = Provider<PhotoPicker>((ref) => ImagePickerPhotoPicker());
