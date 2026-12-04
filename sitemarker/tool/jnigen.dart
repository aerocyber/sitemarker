import 'dart:io';
import 'package:jnigen/jnigen.dart';

void main(List<String> args) async {
  final packageRoot = Platform.script.resolve('../');
  final generator = JniGenerator(
    input: Input(
      classes: ['android.app.Activity', 'android.content.Intent'],
      androidSdk: AndroidSdk(addGradleDeps: true),
    ),
    output: Output(
      dart: DartOutput(
        path: packageRoot.resolve('lib/core/platform/android_intent.g.dart'),
        structure: OutputStructure.singleFile,
      ),
    ),
  );

  await generator.generate();
}
