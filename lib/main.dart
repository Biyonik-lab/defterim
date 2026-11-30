import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'config.dart';
import 'data/app_state.dart';
import 'screens/home_screen.dart';
import 'screens/setup_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.init();
  runApp(ChangeNotifierProvider.value(value: state, child: const NotlarimApp()));
}

class NotlarimApp extends StatelessWidget {
  const NotlarimApp({super.key});

  @override
  Widget build(BuildContext context) {
    final mode = context.select<AppState, ThemeMode>((s) => s.loading ? ThemeMode.light : s.themeMode);
    return MaterialApp(
      title: appTitle,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: mode,
      home: Consumer<AppState>(
        builder: (context, state, _) {
          if (state.loading) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          return state.loggedIn ? const HomeScreen() : const SetupScreen();
        },
      ),
    );
  }
}
