import 'package:flutter/widgets.dart';

import 'sos_service.dart';

/// Gives every screen the [SosService] and rebuilds them when it changes.
class ServiceScope extends InheritedNotifier<SosService> {
  const ServiceScope({super.key, required SosService service, required super.child}) : super(notifier: service);

  static SosService of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ServiceScope>()!.notifier!;

  /// Same service, without rebuilding the caller when it changes.
  static SosService read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ServiceScope>()!.notifier!;
}
