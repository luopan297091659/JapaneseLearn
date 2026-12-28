import 'package:flutter/material.dart';

class AutomaticStudyButton extends StatelessWidget {
  final bool active;
  final VoidCallback? onPressed;

  const AutomaticStudyButton({
    super.key,
    required this.active,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: active ? '停止自动学习' : '开始自动学习',
      child: TextButton.icon(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: active ? colors.onPrimary : colors.primary,
          backgroundColor: active ? colors.primary : colors.primaryContainer,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: const StadiumBorder(),
          tapTargetSize: MaterialTapTargetSize.padded,
          visualDensity: VisualDensity.compact,
        ),
        icon:
            Icon(active ? Icons.pause_rounded : Icons.repeat_rounded, size: 19),
        label: Text(active ? '自动中' : '自动学习',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      ),
    );
  }
}
