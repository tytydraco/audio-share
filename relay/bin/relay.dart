import 'dart:io';

import 'package:audio_share_relay/relay.dart';

/// Usage: relay [port]   (default 8080, or the PORT environment variable)
Future<void> main(List<String> args) async {
  final port = int.parse(
    args.firstOrNull ?? Platform.environment['PORT'] ?? '8080',
  );
  final relay = await Relay.start(port: port);
  stdout.writeln('Audio Share relay listening on port ${relay.port}');
}
