import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'state/app_providers.dart';
import 'utils/ui_helpers.dart';

void main() {
  runApp(const ProviderScope(child: XpenseSplitApp()));
}

class XpenseSplitApp extends ConsumerWidget {
  const XpenseSplitApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      title: 'XpenseSplit',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppPalette.emerald600,
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: AppPalette.slate50,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppPalette.emerald600,
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0B1120),
      ),
      home: auth.initializing
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : (auth.user == null ? const LoginScreen() : const HomeScreen()),
    );
  }
}
