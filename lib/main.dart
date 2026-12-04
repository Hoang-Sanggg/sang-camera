import 'package:flutter/material.dart';

import 'app_services.dart';
import 'ui/screens/sessions_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = await AppServices.create();
  runApp(SangCameraApp(services: services));
}

class SangCameraApp extends StatelessWidget {
  const SangCameraApp({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      services: services,
      child: MaterialApp(
        title: 'Sang Camera',
        debugShowCheckedModeBanner: false,
        theme: buildLightTheme(),
        darkTheme: buildDarkTheme(),
        // Mặc định tối — phù hợp khi chụp, đỡ chói mắt khách.
        themeMode: ThemeMode.dark,
        home: const SessionsScreen(),
      ),
    );
  }
}
