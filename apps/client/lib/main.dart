import 'package:material_ui/material_ui.dart';

import 'listen_page.dart';
import 'platform.dart';
import 'settings.dart';
import 'sync_player.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Engine.init();
  await Settings.load();
  final player = SyncPlayer();
  await enableBackground(player);
  runApp(RadioClientApp(player: player));
}

class RadioClientApp extends StatelessWidget {
  const RadioClientApp({super.key, required this.player});

  final SyncPlayer player;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Radio Client',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      home: Scaffold(
        appBar: AppBar(title: const Text('Radio Client')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ListenPage(player: player),
            ),
          ),
        ),
      ),
    );
  }
}
