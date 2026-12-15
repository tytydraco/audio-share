import 'package:material_ui/material_ui.dart';

import '../listen/sync_player.dart';
import '../settings.dart';

class ListenPage extends StatefulWidget {
  const ListenPage({super.key});

  @override
  State<ListenPage> createState() => _ListenPageState();
}

class _ListenPageState extends State<ListenPage> {
  final _player = SyncPlayer();
  final _address = Settings.text('listen.address', '');

  @override
  void dispose() {
    _player.dispose();
    _address.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_player.status == ListenStatus.stopped) {
      if (_address.text.trim().isNotEmpty) _player.play(_address.text);
    } else {
      _player.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _player,
      builder: (context, _) {
        final p = _player;
        final stopped = p.status == ListenStatus.stopped;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _address,
              enabled: stopped,
              decoration: const InputDecoration(
                labelText: 'Address',
                hintText: 'ssh.tytydraco.xyz:8080 or 192.168.1.20',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
              onSubmitted: (_) => _toggle(),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _toggle,
              icon: Icon(stopped ? Icons.play_arrow : Icons.stop),
              label: Text(stopped ? 'Listen' : 'Stop'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                const Icon(Icons.volume_up),
                Expanded(
                  child: Slider(
                    value: p.volume.clamp(0, 100),
                    max: 100,
                    onChanged: p.setVolume,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(switch (p.status) {
              ListenStatus.stopped => 'Not listening',
              ListenStatus.connecting => 'Connecting…',
              ListenStatus.buffering => 'Buffering…',
              ListenStatus.playing =>
                'Live · ${(p.delay.inMilliseconds / 1000).toStringAsFixed(1)} s behind',
            }, textAlign: TextAlign.center),
          ],
        );
      },
    );
  }
}
