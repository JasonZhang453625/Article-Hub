import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'config/backend_config.dart';
import 'shared/utils/app_log.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  AppLog.installGlobalHandlers();
  await AppLog.init();

  BackendConfig.validate();

  runApp(const ProviderScope(child: App()));
}
