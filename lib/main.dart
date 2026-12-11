import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'config/backend_config.dart';
import 'shared/utils/app_log.dart';
import 'shared/widgets/glass_surface.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  AppLog.installGlobalHandlers();
  await AppLog.init();

  BackendConfig.validate();

  // Warm the shared Liquid Glass fragment shader asynchronously so opening the
  // drawer or glass controls for the first time never stalls on compilation.
  unawaited(GlassShaderPrograms.loadSurface());

  runApp(const ProviderScope(child: App()));
}
