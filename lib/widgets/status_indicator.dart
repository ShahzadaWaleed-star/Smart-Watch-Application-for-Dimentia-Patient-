import 'package:flutter/material.dart';

import '../screens/home_screen.dart';

class StatusIndicator extends StatelessWidget {
  const StatusIndicator({super.key, required this.status});

  final AssistantStatus status;

  @override
  Widget build(BuildContext context) {
    final details = switch (status) {
      AssistantStatus.listening => (Colors.blue, 'Listening...'),
      AssistantStatus.thinking => (Colors.amber, 'Thinking...'),
      AssistantStatus.speaking => (Colors.green, 'Speaking...'),
      AssistantStatus.idle => (Colors.grey, 'Press the button to talk'),
    };

    return Semantics(
      liveRegion: true,
      label: details.$2,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(color: details.$1, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Text(
            details.$2,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Color(0xFF203A52),
            ),
          ),
        ],
      ),
    );
  }
}
