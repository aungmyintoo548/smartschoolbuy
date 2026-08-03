import 'package:flutter/material.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';

/// Renders a lesson attachment that has already been downloaded to disk.
///
/// This deliberately takes a local [filePath] rather than a URL: the download
/// happens before navigation, so the page opens straight into the document and
/// keeps working after the pre-signed link that supplied it has expired.
class LessonAttachmentViewerPage extends StatefulWidget {
  final String filePath;
  final String title;

  const LessonAttachmentViewerPage({
    super.key,
    required this.filePath,
    required this.title,
  });

  @override
  State<LessonAttachmentViewerPage> createState() =>
      _LessonAttachmentViewerPageState();
}

class _LessonAttachmentViewerPageState
    extends State<LessonAttachmentViewerPage> {
  String? errorMessage;
  int totalPages = 0;
  int currentPage = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        actions: [
          if (totalPages > 0)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  '${currentPage + 1} / $totalPages',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 64, color: Colors.red),
              const SizedBox(height: 16),
              Text(
                errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, color: Colors.red),
              ),
            ],
          ),
        ),
      );
    }

    return PDFView(
      filePath: widget.filePath,
      enableSwipe: true,
      swipeHorizontal: false,
      autoSpacing: true,
      pageFling: true,
      pageSnap: true,
      defaultPage: 0,
      fitPolicy: FitPolicy.BOTH,
      preventLinkNavigation: false,
      onRender: (pages) {
        setState(() {
          totalPages = pages ?? 0;
        });
      },
      onError: (error) {
        setState(() {
          errorMessage = 'Error displaying PDF: $error';
        });
      },
      onPageError: (page, error) {},
      onViewCreated: (PDFViewController pdfViewController) {},
      onPageChanged: (int? page, int? total) {
        if (page != null) {
          setState(() {
            currentPage = page;
          });
        }
      },
    );
  }
}
