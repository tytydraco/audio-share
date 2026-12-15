import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../host/broadcaster.dart';

class HostPage extends StatefulWidget {
  const HostPage({super.key});

  @override
  State<HostPage> createState() => _HostPageState();
}

class _HostPageState extends State<HostPage> {
  final _broadcaster = Broadcaster();
  final _port = TextEditingController(text: '8000');

  @override
  void dispose() {
    _broadcaster.dispose();
    _port.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_broadcaster.status == BroadcastStatus.idle) {
      _broadcaster.start(int.tryParse(_port.text) ?? 8000);
    } else {
      _broadcaster.stop();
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
            TextField(
              controller: _port,
              enabled: idle,
              decoration: const InputDecoration(
                labelText: 'Port',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
                  subtitle: Text('Browser or VLC: http://$address/live.mp3'),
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
}
