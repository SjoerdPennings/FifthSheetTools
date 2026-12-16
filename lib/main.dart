import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'ui/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SheetApp());
}

class SheetApp extends StatefulWidget {
  const SheetApp({super.key});

  @override
  State<SheetApp> createState() => _SheetAppState();
}

class _SheetAppState extends State<SheetApp> {
  AppState? _state;
  Object? _error;
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    AppState.load().then((s) {
      setState(() => _state = s);
      _checkForUpdates(s);
    }, onError: (Object e) => setState(() => _error = e));
  }

  /// On start, quietly checks linked GitHub imports and tells the user only
  /// when something was updated.
  Future<void> _checkForUpdates(AppState s) async {
    if (s.linkedImports.isEmpty) return;
    try {
      final (updated, _) = await s.refreshLinked();
      if (updated.isNotEmpty) {
        _messenger.currentState?.showSnackBar(SnackBar(content: Text('Game data updated from ${updated.join(', ')}.')));
      }
    } catch (_) {
      // Offline or GitHub unavailable: try again next start or with "Check for updates".
    }
  }

  ThemeData _theme(Brightness b) => ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF8E1B1B), brightness: b),
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FifthSheetTools',
      scaffoldMessengerKey: _messenger,
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      // AppScope sits above the navigator so every pushed screen can reach it.
      builder: (context, child) {
        if (_error != null) {
          return Scaffold(body: Center(child: Text('Could not start: $_error')));
        }
        if (_state == null) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        return AppScope(state: _state!, child: child!);
      },
      home: const HomeScreen(),
    );
  }
}
