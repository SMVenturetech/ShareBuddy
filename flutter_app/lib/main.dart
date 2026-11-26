import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'state/app_providers.dart';

void main() {
  runApp(const ProviderScope(child: ShareBuddyApp()));
}

class ShareBuddyApp extends ConsumerWidget {
  const ShareBuddyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);

    return MaterialApp(
      title: 'ShareBuddy',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1CC29F),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF6F8FA),
      ),
      home: auth.initializing
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : (auth.user == null ? const LoginScreen() : const HomeScreen()),
    );
  }
}
