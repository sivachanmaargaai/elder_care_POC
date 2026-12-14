import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import '../../domain/entities/lab_report.dart';

/// Displays local bytes only; documents are never sent to an external viewer.
class LabDocumentPreview extends StatefulWidget {
  final LabDocument document;
  const LabDocumentPreview({super.key, required this.document});

  @override
  State<LabDocumentPreview> createState() => _LabDocumentPreviewState();
}

class _LabDocumentPreviewState extends State<LabDocumentPreview> {
  final _controller = PdfViewerController();
  int _page = 1;
  int _pages = 0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (widget.document.isImage) {
      return InteractiveViewer(
        minScale: 1,
        maxScale: 5,
        child: Center(
          child: Image.memory(
            widget.document.bytes,
            fit: BoxFit.contain,
            semanticLabel: 'Selected report image',
            errorBuilder: (_, _, _) => const Center(
              child: Text(
                'Image preview unavailable. Choose another file if this image is damaged.',
              ),
            ),
          ),
        ),
      );
    }
    return Column(
      children: [
        Expanded(
          child: PdfViewer(
            PdfDocumentRefData(
              widget.document.bytes,
              sourceName: widget.document.name,
              // Different uploads can share a filename; never reuse their bytes.
              key: PdfDocumentRefKey(widget.document.name, [widget.document]),
            ),
            controller: _controller,
            params: PdfViewerParams(
              backgroundColor: colors.surfaceContainerHighest,
              linkHandlerParams: PdfLinkHandlerParams(onLinkTap: (_) {}),
              onViewerReady: (document, _) {
                if (mounted) setState(() => _pages = document.pages.length);
              },
              onPageChanged: (page) {
                if (mounted && page != null) setState(() => _page = page);
              },
              errorBannerBuilder: (_, _, _, _) => const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'PDF preview unavailable. The file may be damaged or password protected.',
                  ),
                ),
              ),
            ),
          ),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: 'Previous page',
              onPressed: _pages > 0 && _page > 1
                  ? () => _controller.goToPage(pageNumber: _page - 1)
                  : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Text(_pages == 0 ? 'PDF preview' : 'Page $_page of $_pages'),
            IconButton(
              tooltip: 'Next page',
              onPressed: _page < _pages
                  ? () => _controller.goToPage(pageNumber: _page + 1)
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
            IconButton(
              tooltip: 'Zoom out',
              onPressed: _pages > 0 ? () => _controller.zoomDown() : null,
              icon: const Icon(Icons.zoom_out),
            ),
            IconButton(
              tooltip: 'Zoom in',
              onPressed: _pages > 0 ? () => _controller.zoomUp() : null,
              icon: const Icon(Icons.zoom_in),
            ),
          ],
        ),
      ],
    );
  }
}

/// A waiting animation, deliberately independent of extraction progress.
class LabDocumentScan extends StatefulWidget {
  final Widget preview;
  const LabDocumentScan({super.key, required this.preview});

  @override
  State<LabDocumentScan> createState() => _LabDocumentScanState();
}

class _LabDocumentScanState extends State<LabDocumentScan>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scan = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _scan.stop();
      _scan.value = .5;
    } else if (!_scan.isAnimating) {
      _scan.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _scan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        fit: StackFit.expand,
        children: [
          AbsorbPointer(child: widget.preview),
          ExcludeSemantics(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _scan,
                builder: (_, _) => Align(
                  alignment: Alignment(0, _scan.value * 2 - 1),
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: primary,
                      boxShadow: [
                        BoxShadow(
                          color: primary.withValues(alpha: .4),
                          blurRadius: 12,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class LabUploadSteps extends StatelessWidget {
  final int current;
  const LabUploadSteps({super.key, required this.current});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const labels = ['Upload', 'Analysis', 'Review', 'Complete'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                label:
                    'Step ${i + 1}: ${labels[i]}${i == current
                        ? ", current step"
                        : i < current
                        ? ", completed"
                        : ""}',
                child: ExcludeSemantics(
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 15,
                        backgroundColor: i <= current
                            ? colors.primary
                            : colors.surfaceContainerHighest,
                        foregroundColor: i <= current
                            ? colors.onPrimary
                            : colors.onSurfaceVariant,
                        child: i < current
                            ? const Icon(Icons.check, size: 18)
                            : Text('${i + 1}'),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        labels[i],
                        style: Theme.of(context).textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
