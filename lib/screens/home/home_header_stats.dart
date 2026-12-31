import 'package:flutter/material.dart';

/// Keeps the complete statistics row visible within the home header.
class HomeHeaderStats extends StatelessWidget {
  final String level;
  final int totalXp;
  final int todayXp;
  final bool checkedIn;
  final VoidCallback onCheckin;

  const HomeHeaderStats({
    super.key,
    required this.level,
    required this.totalXp,
    required this.todayXp,
    required this.checkedIn,
    required this.onCheckin,
  });

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _StatBadge(icon: Icons.star, color: Colors.amber, label: level),
        const SizedBox(width: 6),
        _StatBadge(
            icon: Icons.diamond_rounded,
            color: Colors.amberAccent,
            label: '${totalXp}XP'),
        const SizedBox(width: 6),
        _StatBadge(
            icon: Icons.trending_up_rounded,
            color: Colors.greenAccent,
            label: '+$todayXp'),
        const SizedBox(width: 6),
        GestureDetector(
          onTap: onCheckin,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: checkedIn
                  ? const Color(0xFF4CAF50).withValues(alpha: 0.5)
                  : const Color(0xFFFF6B6B).withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: checkedIn
                    ? const Color(0xFF81C784).withValues(alpha: 0.6)
                    : const Color(0xFFFF8A80).withValues(alpha: 0.6),
              ),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(
                checkedIn
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 13,
                color: Colors.white,
              ),
              const SizedBox(width: 3),
              Text(
                checkedIn ? '已签到' : '未签到',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _StatBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;

  const _StatBadge(
      {required this.icon, required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
      ]),
    );
  }
}
