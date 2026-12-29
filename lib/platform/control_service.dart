import 'dart:convert';

import 'package:dbus/dbus.dart';

import '../state/controllers.dart';
import 'platform_services.dart';

const controlName = 'io.github.yptux.App';
const controlInterface = 'io.github.yptux.Control';
final controlPath = DBusObjectPath('/io/github/yptux/App');

/// The status schema served to `yptuxctl`; pass it to [ControlService.start].
Map<String, Object> controlStatus(TimerController timer) => {
  'state': timer.phase.name,
  'subject': timer.active?.title ?? '',
  'elapsed': timer.elapsed.inSeconds,
  'today': timer.todayTotal.inSeconds,
};

/// Pure ASCII without apostrophes, so `yptuxctl` can unquote what `gdbus` and
/// `busctl` print without a JSON parser.
String controlJson(Map<String, Object> value) =>
    jsonEncode(value).replaceAllMapped(
      RegExp(r"['\u007f-\uffff]"),
      (match) =>
          '\\u${match[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
    );

/// A Waybar `custom` module with `return-type: json`.
Map<String, Object> waybarStatus(Map<String, Object> status) {
  final state = '${status['state'] ?? 'idle'}';
  final subject = '${status['subject'] ?? ''}';
  String clock(Object? seconds) {
    final minutes = (seconds is int ? seconds : 0) ~/ 60;
    return '${minutes ~/ 60}:${'${minutes % 60}'.padLeft(2, '0')}';
  }

  final today = 'Today ${clock(status['today'])}';
  // Waybar reads both strings as Pango markup.
  String escape(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
  return {
    'text': state == 'idle'
        ? clock(status['today'])
        : escape('$subject ${clock(status['elapsed'])}'.trim()),
    'tooltip': state == 'idle'
        ? today
        : '${escape('$subject ($state)'.trim())}\n$today',
    'class': state,
  };
}

class DbusControlService implements ControlService {
  DbusControlService({DBusClient? bus}) : _bus = bus ?? DBusClient.session();

  final DBusClient _bus;

  @override
  Future<bool> start({
    required Future<void> Function(RemoteCommand command) onCommand,
    required Future<void> Function(int subjectId) onStart,
    required Map<String, Object> Function() status,
  }) async {
    const timeout = Duration(seconds: 5);
    try {
      // Exported first: a second launch may call as soon as the name is ours.
      await _bus
          .registerObject(_Control(onCommand, onStart, status))
          .timeout(timeout);
      final reply = await _bus
          .requestName(controlName, flags: {DBusRequestNameFlag.doNotQueue})
          .timeout(timeout);
      if (reply != DBusRequestNameReply.exists) return true;
    } on Object {
      return true;
    }
    try {
      await _bus
          .callMethod(
            destination: controlName,
            path: controlPath,
            interface: controlInterface,
            name: 'Show',
          )
          .timeout(timeout);
    } on Object {
      // A hung instance still owns the timer; never run a second one.
    }
    await _bus.close();
    return false;
  }

  @override
  Future<void> close() => _bus.close();
}

class _Control extends DBusObject {
  _Control(this.onCommand, this.onStart, this.status) : super(controlPath);

  final Future<void> Function(RemoteCommand) onCommand;
  final Future<void> Function(int) onStart;
  final Map<String, Object> Function() status;

  static const _commands = {
    'Toggle': RemoteCommand.toggle,
    'Run': RemoteCommand.run,
    'Stop': RemoteCommand.stop,
    'Show': RemoteCommand.show,
    'Mini': RemoteCommand.mini,
    'Lock': RemoteCommand.lock,
  };

  @override
  List<DBusIntrospectInterface> introspect() {
    final text = [
      DBusIntrospectArgument(DBusSignature('s'), DBusArgumentDirection.out),
    ];
    return [
      DBusIntrospectInterface(
        controlInterface,
        methods: [
          for (final name in _commands.keys) DBusIntrospectMethod(name),
          DBusIntrospectMethod(
            'Start',
            args: [
              DBusIntrospectArgument(
                DBusSignature('x'),
                DBusArgumentDirection.in_,
                name: 'subject',
              ),
            ],
          ),
          DBusIntrospectMethod('Status', args: text),
          DBusIntrospectMethod('Waybar', args: text),
        ],
      ),
    ];
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall methodCall) async {
    if (methodCall.interface != null &&
        methodCall.interface != controlInterface) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    final Future<void> Function() run;
    if (_commands[methodCall.name] case final command?) {
      run = () => onCommand(command);
    } else if (methodCall.name == 'Start') {
      if (methodCall.signature != DBusSignature('x')) {
        return DBusMethodErrorResponse.invalidArgs();
      }
      run = () => onStart(methodCall.values.single.asInt64());
    } else {
      final value = switch (methodCall.name) {
        'Status' => status(),
        'Waybar' => waybarStatus(status()),
        _ => null,
      };
      return value == null
          ? DBusMethodErrorResponse.unknownMethod()
          : DBusMethodSuccessResponse([DBusString(controlJson(value))]);
    }
    try {
      // Stopping may wait on the network; do not keep the caller that long.
      await run().timeout(const Duration(seconds: 10), onTimeout: () {});
    } on Object {
      return DBusMethodErrorResponse.failed('${methodCall.name} failed');
    }
    return DBusMethodSuccessResponse();
  }
}
