import 'package:material_ui/material_ui.dart';

/// Hosting needs native capture, which the web build doesn't have.
class HostPage extends StatelessWidget {
  const HostPage({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
