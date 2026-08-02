import 'dart:io';

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Shows an attached photo at full size.
///
/// A receipt is attached to be read, and a 34-pixel thumbnail cannot be. Opens
/// black and edge to edge, pinch to zoom, with the way out and — where the
/// caller allows it — the way to remove it in the bar.
Future<void> showImageViewer(
  BuildContext context,
  File file, {
  VoidCallback? onDelete,
}) {
  return Navigator.push<void>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _ImageViewer(file: file, onDelete: onDelete),
    ),
  );
}

class _ImageViewer extends StatelessWidget {
  const _ImageViewer({required this.file, this.onDelete});

  final File file;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: const CloseButton(),
        actions: [
          if (onDelete != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'إزالة الصورة',
              onPressed: () {
                Navigator.pop(context);
                onDelete!();
              },
            ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(
          maxScale: 5,
          child: Image.file(
            file,
            fit: BoxFit.contain,
            errorBuilder: (context, _, _) => const Padding(
              padding: EdgeInsets.all(Insets.xl),
              child: Text(
                'تعذر عرض الصورة',
                style: TextStyle(color: Colors.white70),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
