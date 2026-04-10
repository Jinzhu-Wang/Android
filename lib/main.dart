import 'package:flutter/material.dart';

import 'screens/home_page.dart';

void main() {
  runApp(const SeatPlannerApp());
}

class SeatPlannerApp extends StatelessWidget {
  const SeatPlannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '智能排座助手',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}
