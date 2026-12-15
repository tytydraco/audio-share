import 'dart:async';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';

import 'encoder.dart';

/// Runs ffmpeg in-process through ffmpeg_kit.
Future<FfmpegJob> ffmpegKitRunner(List<String> args) async {
  final done = Completer<String?>();
  final session = await FFmpegKit.executeWithArgumentsAsync(args, (s) async {
    final code = await s.getReturnCode();
    if (ReturnCode.isSuccess(code) || ReturnCode.isCancel(code)) {
      done.complete(null);
    } else {
      final output = (await s.getOutput())?.trim() ?? '';
      done.complete(output.isEmpty ? 'ffmpeg exited with $code' : output);
    }
  });
  return _KitJob(session.getSessionId(), done.future);
}

class _KitJob implements FfmpegJob {
  _KitJob(this._id, this.done);
  final int? _id;
  @override
  final Future<String?> done;
  @override
  Future<void> cancel() => FFmpegKit.cancel(_id);
}
