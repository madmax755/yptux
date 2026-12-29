import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/platform/control_service.dart';
import 'package:yptux/platform/platform_services.dart';

import 'test_bus.dart';

void main() {
  test('control JSON needs no unquoting beyond backslashes', () {
    const value = {'subject': 'Bo\'s "数学" 📚\n'};
    final json = controlJson(value);
    expect(json, matches(RegExp(r'^[ -~]*$')));
    expect(json, isNot(contains("'")));
    expect(jsonDecode(json), value);
  });

  test('waybar output escapes markup and names the state', () {
    expect(
      waybarStatus({
        'state': 'running',
        'subject': 'R&D',
        'elapsed': 3725,
        'today': 7200,
      }),
      {
        'text': 'R&amp;D 1:02',
        'tooltip': 'R&amp;D (running)\nToday 2:00',
        'class': 'running',
      },
    );
    expect(waybarStatus({'state': 'idle', 'today': 60}), {
      'text': '0:01',
      'tooltip': 'Today 0:01',
      'class': 'idle',
    });
  });

  test('a second instance shows the first and backs off', () async {
    await withBus(markTestSkipped, (bus) async {
      final commands = <RemoteCommand>[];
      final started = <int>[];
      Future<void> record(RemoteCommand c) async => commands.add(c);
      Map<String, Object> status() => {'state': 'paused'};

      final first = DbusControlService(bus: bus.client());
      expect(
        await first.start(
          onCommand: record,
          onStart: (id) async => started.add(id),
          status: status,
        ),
        isTrue,
      );
      final second = DbusControlService(bus: bus.client());
      expect(
        await second.start(
          onCommand: record,
          onStart: (_) async {},
          status: status,
        ),
        isFalse,
      );
      expect(commands, [RemoteCommand.show]);

      final remote = DBusRemoteObject(
        bus.client(),
        name: controlName,
        path: controlPath,
      );
      for (final method in ['Toggle', 'Stop', 'Mini']) {
        await remote.callMethod(controlInterface, method, const []);
      }
      expect(commands.skip(1), [
        RemoteCommand.toggle,
        RemoteCommand.stop,
        RemoteCommand.mini,
      ]);
      await remote.callMethod(controlInterface, 'Start', [const DBusInt64(7)]);
      expect(started, [7]);
      await expectLater(
        remote.callMethod(controlInterface, 'Start', [const DBusString('7')]),
        throwsA(isA<DBusMethodResponseException>()),
      );
      final reply = await remote.callMethod(
        controlInterface,
        'Status',
        const [],
      );
      expect(jsonDecode(reply.returnValues.single.asString()), status());
      await first.close();
    });
  });

  test('yptuxctl round-trips through gdbus and busctl', () async {
    await withBus(markTestSkipped, (bus) async {
      const subject = 'Bo\'s "A\\B" 数学';
      final commands = <RemoteCommand>[];
      final started = <int>[];
      final service = DbusControlService(bus: bus.client());
      await service.start(
        onCommand: (c) async => commands.add(c),
        onStart: (id) async => started.add(id),
        status: () => {'state': 'running', 'subject': subject},
      );

      var tools = 0;
      for (final tool in ['gdbus', 'busctl']) {
        final found = await Process.run('sh', ['-c', 'command -v $tool']);
        if (found.exitCode != 0) continue;
        tools++;
        final path = await Directory.systemTemp.createTemp('yptux-path');
        addTearDown(() => path.delete(recursive: true));
        final sed = await Process.run('sh', ['-c', 'command -v sed']);
        for (final binary in [found, sed]) {
          final target = '${binary.stdout}'.trim();
          await Link('${path.path}/${target.split('/').last}').create(target);
        }
        Future<ProcessResult> ctl(List<String> args) => Process.run(
          '/bin/sh',
          ['packaging/yptuxctl', ...args],
          environment: {
            'PATH': path.path,
            'DBUS_SESSION_BUS_ADDRESS': bus.address,
          },
          stdoutEncoding: utf8,
        );

        final status = await ctl(['status']);
        expect(status.stderr, isEmpty, reason: tool);
        expect(jsonDecode('${status.stdout}')['subject'], subject);
        final waybar = await ctl(['status', '--waybar']);
        expect(jsonDecode('${waybar.stdout}')['class'], 'running');
        expect((await ctl(['toggle'])).exitCode, 0);
        expect(commands.removeLast(), RemoteCommand.toggle);
        expect((await ctl(['lock'])).exitCode, 0);
        expect(commands.removeLast(), RemoteCommand.lock);
        expect((await ctl(['start', '42'])).exitCode, 0, reason: tool);
        expect(started.removeLast(), 42);
        expect((await ctl(['start', 'x; reboot'])).exitCode, 2);
        expect(started, isEmpty);
      }

      await service.close();
      if (tools == 0) return markTestSkipped('no gdbus or busctl');
      final stopped = await Process.run(
        '/bin/sh',
        ['packaging/yptuxctl', 'status'],
        environment: {'DBUS_SESSION_BUS_ADDRESS': bus.address},
      );
      expect(stopped.exitCode, 1);
      expect(stopped.stderr, 'yptuxctl: yptux is not running\n');
    });
  });
}
