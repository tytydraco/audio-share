import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'ui/host_page_stub.dart' if (dart.library.ffi) 'ui/host_page.dart';
import 'settings.dart';
import 'ui/listen_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await Settings.load();
  runApp(const AudioShareApp());
}

/// Only desktops can capture and send their system audio.
final canHost =
    !kIsWeb &&
    const {
      TargetPlatform.linux,
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }.contains(defaultTargetPlatform);

class AudioShareApp extends StatelessWidget {
  const AudioShareApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Audio Share',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _hosting = canHost && Settings.flag('home.hosting', false);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Audio Share'),
        actions: [
          if (canHost)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('Listen'),
                    icon: Icon(Icons.headphones),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('Host'),
                    icon: Icon(Icons.cell_tower),
                  ),
                ],
                selected: {_hosting},
                onSelectionChanged: (s) {
                  setState(() => _hosting = s.single);
                  Settings.setFlag('home.hosting', _hosting);
                },
              ),
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            // Both pages stay alive so switching tabs never stops audio.
            child: IndexedStack(
              index: _hosting ? 1 : 0,
              children: [const ListenPage(), if (canHost) const HostPage()],
            ),
          ),
        ),
      ),
    );
  }
}
