import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Loads the next page when the end of this scrollable approaches.
class LoadMoreHandler extends StatefulWidget {
  const LoadMoreHandler({
    required this.child,
    required this.nextPage,
    required this.onLoadMore,
    this.extentTrigger,
  });

  final Widget child;
  final String? nextPage;
  final AsyncCallback onLoadMore;
  final double? extentTrigger;

  @override
  State<LoadMoreHandler> createState() => _LoadMoreHandlerState();
}

class _LoadMoreHandlerState extends State<LoadMoreHandler> {
  ScrollMetrics? _metrics;
  String? _requestedPage;
  bool _scheduled = false;
  bool _loading = false;

  @override
  void didUpdateWidget(covariant LoadMoreHandler oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.nextPage != widget.nextPage) {
      _requestedPage = null;
      _scheduleCheck();
    }
  }

  void _scheduleCheck() {
    if (_scheduled ||
        _loading ||
        widget.nextPage == null ||
        widget.nextPage == _requestedPage) {
      return;
    }
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _scheduled = false;
      final metrics = _metrics;
      final page = widget.nextPage;
      if (metrics == null ||
          page == null ||
          page == _requestedPage ||
          metrics.extentAfter >
              (widget.extentTrigger ?? metrics.viewportDimension / 2)) {
        return;
      }

      _requestedPage = page;
      _loading = true;
      try {
        await widget.onLoadMore();
      } finally {
        _loading = false;
        if (mounted && widget.nextPage != page) _scheduleCheck();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 &&
            notification.metrics.axis == Axis.vertical) {
          _metrics = notification.metrics;
          _scheduleCheck();
        }
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth == 0 &&
              notification.metrics.axis == Axis.vertical) {
            _metrics = notification.metrics;
            if (notification is ScrollStartNotification &&
                notification.dragDetails != null &&
                !_loading) {
              // A new drag may retry a page that previously failed.
              _requestedPage = null;
            }
            _scheduleCheck();
          }
          return false;
        },
        child: widget.child,
      ),
    );
  }
}
