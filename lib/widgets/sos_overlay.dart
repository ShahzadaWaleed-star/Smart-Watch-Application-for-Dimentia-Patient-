import 'package:flutter/material.dart';

class SosOverlay extends StatelessWidget {
  const SosOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0xFFF0FAFF),
        child: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 132,
                  height: 132,
                  decoration: const BoxDecoration(
                    color: Color(0xFFE0F2EA),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.favorite_rounded,
                    size: 78,
                    color: Color(0xFF1F9D69),
                  ),
                ),
                const SizedBox(height: 28),
                const Text(
                  'Help is on the way',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 34,
                    height: 1.15,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF12344D),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
