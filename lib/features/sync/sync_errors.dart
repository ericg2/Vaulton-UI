/// Typed sync failures so callers never classify errors with string matching.
enum SyncErrorKind {
  cancelled,
  sourceUnavailable,
  destinationUnavailable,
  quotaExceeded,
  insufficientSpace,
  corruptManifest,
}

class SyncException implements Exception {
  const SyncException(this.kind, this.message);
  final SyncErrorKind kind;
  final String message;

  @override
  String toString() => message;
}

class SyncSourceUnavailableException extends SyncException {
  const SyncSourceUnavailableException([String? message])
    : super(
        SyncErrorKind.sourceUnavailable,
        message ?? 'Source folder is no longer available.',
      );
}

class SyncCancelledException extends SyncException {
  const SyncCancelledException([String? message])
    : super(SyncErrorKind.cancelled, message ?? 'Sync cancelled.');
}

class SyncDestinationUnavailableException extends SyncException {
  const SyncDestinationUnavailableException([String? message])
    : super(
        SyncErrorKind.destinationUnavailable,
        message ?? 'Destination folder or data folder is unavailable.',
      );
}

class SyncQuotaExceededException extends SyncException {
  const SyncQuotaExceededException([String? message])
    : super(
        SyncErrorKind.quotaExceeded,
        message ?? 'Destination quota exceeded.',
      );
}

class SyncInsufficientSpaceException extends SyncException {
  const SyncInsufficientSpaceException([String? message])
    : super(
        SyncErrorKind.insufficientSpace,
        message ?? 'Insufficient free space.',
      );
}

class SyncManifestCorruptException extends SyncException {
  const SyncManifestCorruptException([String? message])
    : super(
        SyncErrorKind.corruptManifest,
        message ?? 'Sync manifest is corrupt.',
      );
}
