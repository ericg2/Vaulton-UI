import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data_folder_encryption.dart';
import 'point_validation.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/scopes.dart';
import '../../core/source_schemas.dart';
import '../../core/util.dart';
import '../../core/vaulton.dart';
import '../../core/widgets.dart';
import '../backups/backup_flow.dart';
import '../backups/jobs_page.dart';
import '../backups/repo_page.dart';
import '../backups/snapshot_browser.dart';
import '../files/files_page.dart';
import '../transfers/transfer_manager.dart';
import 'root_shares_page.dart';
import 'share_logic.dart';

part 'storage_roots.dart';
part 'storage_points.dart';
part 'storage_jobs_sheet.dart';

/// One Storage destination: locations with their data folders and backup
/// vaults shown together, so related items are never on separate screens.
class StoragePage extends StatelessWidget {
  const StoragePage({super.key});

  @override
  Widget build(BuildContext context) => const RootsTab();
}

/// Opens a folder or vault from the grouped Storage list. Encrypted Data
/// Folders must be unlocked before their files can be shown.
void openPointFromStorage(
  BuildContext ctx,
  WidgetRef ref,
  Point point, {
  required bool repo,
}) {
  if (repo) {
    Navigator.push(
      ctx,
      MaterialPageRoute(
        builder: (_) => RepoPage(repoId: point.id, repo: point),
      ),
    );
    return;
  }
  if (point.isUnlocked) {
    Navigator.push(
      ctx,
      MaterialPageRoute(builder: (_) => FilesPage(initialPointId: point.id)),
    );
    return;
  }
  unawaited(
    unlockDataFolderWithPrompt(
      ctx,
      vaulton: ref.read(vaultonProvider),
      point: point,
      accountPassword: ref.read(authProvider.notifier).accountPassword,
    ),
  );
}

// ================================================================== ROOTS
const typeLabels = <String, String>{
  'fs': 'Local Disk',
  's3': 'Amazon S3',
  'azblob': 'Azure Blob Storage',
  'azdls': 'Azure Data Lake Storage',
  'azfile': 'Azure Files',
  'b2': 'Backblaze B2',
  'gcs': 'Google Cloud Storage',
  'gdrive': 'Google Drive',
  'onedrive': 'Microsoft OneDrive',
  'dropbox': 'Dropbox',
  'ftp': 'FTP Server',
  'webdav': 'WebDAV Server',
  'pcloud': 'pCloud',
  'alluxio': 'Alluxio',
  'cos': 'Cloud Object Storage',
  'd1': 'Cloudflare D1',
  'dbfs': 'Databricks File System',
};
String _sourceLabel(String scheme) => typeLabels[scheme] ?? pretty(scheme);
String _sourceDescription(String scheme) =>
    {
      "fs":
          "Use a directory on the Vaulton server. Select a folder under /mnt.",
      "s3": "Connect to an S3-compatible object storage service.",
      "azblob": "Store files in an Azure Blob Storage container.",
      "azdls": "Connect to an Azure Data Lake Storage filesystem.",
      "azfile": "Connect to an Azure file share.",
      "b2": "Connect to a Backblaze B2 bucket.",
      "gcs": "Connect to a Google Cloud Storage bucket.",
      "gdrive": "Connect to a Google Drive account.",
      "onedrive": "Connect to a Microsoft OneDrive account.",
      "dropbox": "Connect to a Dropbox account.",
      "ftp": "Connect to an FTP server.",
      "webdav": "Connect to a WebDAV server.",
      "pcloud": "Connect to pCloud storage.",
      "alluxio": "Connect to an Alluxio filesystem.",
      "cos": "Connect to a compatible cloud object storage service.",
      "d1": "Connect to a Cloudflare D1 database.",
      "dbfs": "Connect to a Databricks File System.",
    }[scheme] ??
    'Connect an external storage service.';
