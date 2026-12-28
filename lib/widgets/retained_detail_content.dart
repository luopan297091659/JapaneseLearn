import 'package:flutter/material.dart';

/// Keeps the current detail visible while the next item is being fetched.
class RetainedDetailContent extends StatelessWidget {
  final bool loading;
  final Widget child;

  const RetainedDetailContent({
    super.key,
    required this.loading,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(ignoring: loading, child: child),
        if (loading)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(minHeight: 2),
          ),
      ],
    );
  }
}
