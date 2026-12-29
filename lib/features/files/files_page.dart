import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/api_client.dart';
import '../../core/data_folder_encryption.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/event_stream.dart';
import '../../core/util.dart';
import '../../core/vaulton.dart';
import '../../core/widgets.dart';
import '../../platform/desktop_window.dart';
import '../../platform/local_files.dart';
import '../backups/job_detail_page.dart';
import '../transfers/download_sheet.dart';
import '../transfers/transfer_manager.dart';
import '../sync/sync_models.dart';
import '../sync/sync_page.dart';
import '../transfers/transfer_models.dart';
import '../transfers/transfers_page.dart';
import 'file_ops.dart';
import 'folder_picker.dart';
import 'download_location.dart';
import 'preview_page.dart';

part 'files_page_state.dart';
part 'files_page_widgets.dart';

IconData iconFor(Node n) {
  if (n.isDir) return Icons.folder;
  switch (extOf(n.name)) {
    case 'png':
    case 'jpg':
    case 'jpeg':
    case 'gif':
    case 'webp':
    case 'bmp':
    case 'heic':
    case 'svg':
      return Icons.image_outlined;
    case 'mp4':
    case 'mkv':
    case 'mov':
    case 'avi':
    case 'webm':
      return Icons.movie_outlined;
    case 'mp3':
    case 'flac':
    case 'wav':
    case 'ogg':
    case 'm4a':
      return Icons.audiotrack_outlined;
    case 'pdf':
      return Icons.picture_as_pdf_outlined;
    case 'zip':
    case 'tar':
    case 'gz':
    case '7z':
    case 'rar':
      return Icons.folder_zip_outlined;
    case 'txt':
    case 'md':
    case 'doc':
    case 'docx':
      return Icons.description_outlined;
    default:
      return Icons.insert_drive_file_outlined;
  }
}

class FilesPage extends ConsumerStatefulWidget {
  const FilesPage({super.key, this.initialPointId});

  /// Opens this data folder first (used when navigating here from the Storage screen).
  final String? initialPointId;
  @override
  ConsumerState<FilesPage> createState() => _FilesPageState();
}
