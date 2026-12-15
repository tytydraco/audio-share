import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../host/broadcaster.dart';
import '../listen/sync_player.dart';

/// The relay that relay mode starts with; any relay address can be typed in.
const defaultRelay = 'http://ssh.tytydraco.xyz';

class HostPage extends StatefulWidget {
  const HostPage({super.key});

  @override
  State<HostPage> createState() => _HostPageState();
}

class _HostPageState extends State<HostPage> {
  final _broadcaster = Broadcaster();
  final _port = TextEditingController(text: '8000');
  final _relay = TextEditingController(text: defaultRelay);
  final _room = TextEditingController(text: _randomRoom());
  bool _useRelay = true;

  static String _randomRoom() {
    const letters = 'abcdefghjkmnpqrstuvwxyz23456789';
    final random = Random();
    return List.generate(
      6,
      (_) => letters[random.nextInt(letters.length)],
    ).join();
  }

  @override
  void dispose() {
    _broadcaster.dispose();
    for (final c in [_port, _relay, _room]) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggle() {
    if (_broadcaster.status != BroadcastStatus.idle) {
      _broadcaster.stop();
    } else if (_useRelay) {
      _broadcaster.start(RelayTarget(_relay.text, _room.text));
    } else {
      _broadcaster.start(DirectTarget(int.tryParse(_port.text) ?? 8000));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _broadcaster,
      builder: (context, _) {
        final b = _broadcaster;
        final idle = b.status == BroadcastStatus.idle;
        final live = b.status == BroadcastStatus.live;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: true,
                  label: Text('Relay'),
                  icon: Icon(Icons.public),
                ),
                ButtonSegment(
                  value: false,
                  label: Text('Direct'),
                  icon: Icon(Icons.lan),
                ),
              ],
              selected: {_useRelay},
              onSelectionChanged: idle
                  ? (s) => setState(() => _useRelay = s.single)
                  : null,
            ),
            const SizedBox(height: 16),
            if (_useRelay) ...[
              _field(_relay, 'Relay server', enabled: idle),
              const SizedBox(height: 12),
              _field(
                _room,
                'Room',
                enabled: idle,
                format: FilteringTextInputFormatter.allow(
                  RegExp('[a-zA-Z0-9_-]'),
                ),
              ),
            ] else
              _field(
                _port,
                'Port',
                enabled: idle,
                format: FilteringTextInputFormatter.digitsOnly,
              ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: b.status == BroadcastStatus.starting ? null : _toggle,
              icon: Icon(idle ? Icons.play_arrow : Icons.stop),
              label: Text(idle ? 'Start broadcast' : 'Stop broadcast'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
            ),
            const SizedBox(height: 24),
            ValueListenableBuilder(
              valueListenable: b.level,
              builder: (context, level, _) => LinearProgressIndicator(
                value: level,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 16),
            if (live) ...[
              Text(
                '${b.listeners} listening',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text('Listeners connect to:', style: theme.textTheme.bodySmall),
              for (final address in b.addresses)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: SelectableText(address),
                  subtitle: Text('In a browser: ${_webLink(address)}'),
                  trailing: IconButton(
                    tooltip: 'Copy',
                    icon: const Icon(Icons.copy),
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: address)),
                  ),
                ),
            ],
            if (b.error case final error?)
              Text(error, style: TextStyle(color: theme.colorScheme.error)),
          ],
        );
      },
    );
  }

  /// The player page for [address], for browsers and VLC.
  static String _webLink(String address) {
    final stream = SyncPlayer.streamUrl(address);
    return stream.substring(0, stream.length - 'live'.length);
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    required bool enabled,
    TextInputFormatter? format,
  }) => TextField(
    controller: controller,
    enabled: enabled,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    inputFormatters: [?format],
  );
}
