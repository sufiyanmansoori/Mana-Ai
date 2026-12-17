import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/library_api_data_source.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({
    required this.dataSource,
    required this.onAttach,
    super.key,
  });

  final LibraryApiDataSource dataSource;
  final ValueChanged<LibraryFile> onAttach;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  late Future<List<LibraryFile>> _files;
  bool _isUploading = false;

  @override
  void initState() {
    super.initState();
    _files = widget.dataSource.listFiles();
  }

  Future<void> _refresh() async {
    setState(() => _files = widget.dataSource.listFiles());
    await _files;
  }

  Future<void> _upload() async {
    if (_isUploading) return;
    setState(() => _isUploading = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.any,
        withData: true,
      );
      if (result == null) return;
      var uploaded = 0;
      for (final file in result.files) {
        final bytes = file.bytes;
        final mimeType = _mimeType(file.extension);
        if (bytes == null || bytes.isEmpty || mimeType == null) continue;
        await widget.dataSource.upload(
          fileName: file.name,
          mimeType: mimeType,
          bytes: bytes,
        );
        uploaded += 1;
      }
      final skipped = uploaded < result.files.length;
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              skipped
                  ? '$uploaded file(s) added. Unsupported files were skipped.'
                  : '$uploaded file(s) added to your library.',
            ),
          ),
        );
      }
    } on Exception catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _delete(LibraryFile file) async {
    try {
      await widget.dataSource.delete(file.id);
      await _refresh();
    } on Exception catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Your files are private to your account.',
                ),
              ),
              FilledButton.icon(
                onPressed: _isUploading ? null : _upload,
                icon: _isUploading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.upload_file),
                label: const Text('Upload'),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<LibraryFile>>(
            future: _files,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return _LibraryMessage(
                  message: snapshot.error.toString(),
                  actionLabel: 'Retry',
                  onAction: _refresh,
                );
              }
              final files = snapshot.data ?? const <LibraryFile>[];
              if (files.isEmpty) {
                return const _LibraryMessage(
                  message:
                      'Your library is empty. Upload a file to get started.',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: files.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final file = files[index];
                  return ListTile(
                    leading: const Icon(Icons.insert_drive_file_outlined),
                    title: Text(
                      file.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${_formatBytes(file.byteSize)} · ${file.createdAt.toLocal()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) {
                        if (action == 'attach') widget.onAttach(file);
                        if (action == 'delete') _delete(file);
                      },
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: 'attach',
                          child: Text('Attach to chat'),
                        ),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ),
                    onTap: () => widget.onAttach(file),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String? _mimeType(String? extension) => switch (extension?.toLowerCase()) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        'pdf' => 'application/pdf',
        'docx' =>
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'txt' => 'text/plain',
        'md' => 'text/markdown',
        'csv' => 'text/csv',
        'json' => 'application/json',
        'mp3' => 'audio/mpeg',
        'wav' => 'audio/wav',
        'm4a' => 'audio/mp4',
        'ogg' => 'audio/ogg',
        'webm' => 'video/webm',
        'mp4' => 'video/mp4',
        'mov' => 'video/quicktime',
        _ => null,
      };
}

class _LibraryMessage extends StatelessWidget {
  const _LibraryMessage({
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            if (actionLabel != null) ...[
              const SizedBox(height: 12),
              TextButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
