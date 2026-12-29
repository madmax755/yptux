import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yptux/data/wire.dart';

String _iso(int hour, [int minute = 0]) =>
    DateTime(2026, 12, 29, hour, minute).toUtc().toIso8601String();

int _minutes(int value) => value * 60000;

Map<String, dynamic> session(String subject, int minutes, int hour) => {
  'sb': subject,
  'sm': _minutes(minutes),
  'st': _iso(hour),
};

void main() {
  final now = DateTime(2026, 12, 29, 15);

  group('scalars', () {
    test('ints arrive in several shapes', () {
      expect([12, 12.9, '12', ' 12.5 '].map(asInt), [12, 12, 12, 12]);
      expect(
        [null, 'x', double.nan, true, []].map(asInt),
        everyElement(isNull),
      );
    });

    test('dates are padded and junk is refused', () {
      expect(asDay('2026-9-3'), '2026-09-03');
      expect(asDay('2026-09-03T10:00:00Z'), '2026-09-03');
      expect(asDay('soon'), isNull);
    });

    test('timestamps become local and placeholders mean never', () {
      expect(asInstant('2026-12-29 10:00:00+00:00')!.isUtc, isFalse);
      expect(
        asInstant('2026-12-29 10:00:00.000440+02:00'),
        DateTime.utc(2026, 12, 29, 8, 0, 0, 0, 440).toLocal(),
      );
      expect(asInstant('2019-07-01 00:00:00.000001+00:00'), isNull);
      expect(asInstant('later'), isNull);
      expect(asInstant(1 << 62), isNull);
    });

    test('colours are unsigned ARGB', () {
      expect(asColor(-1), 0xFFFFFFFF);
      expect(asColor('4293227379'), 4293227379);
      expect(asColor(0), isNull);
    });

    test('user id is read from the JWT', () {
      final payload = base64Url.encode(utf8.encode('{"user_id":7}'));
      expect(jwtUserId('a.${payload.replaceAll('=', '')}.c'), 7);
      expect(jwtUserId('garbage'), isNull);
      expect(jwtUserId('a.!!.c'), isNull);
      expect(jwtUserId(null), isNull);
    });
  });

  group('day log', () {
    test('totals and sessions of the same time are not added together', () {
      final day = parseDayLog(
        {
          'sm': _minutes(90),
          'ls': [session(' Maths ', 40, 9), session('Maths', 20, 11)],
        },
        date: '2026-12-29',
        totals: [
          {'id': 1, 'tt': 'Maths', 'co': 5, 'sm': _minutes(60)},
          {'id': 2, 'tt': 'Art', 'sm': '${_minutes(30)}'},
          {'id': 3, 'tt': 'Idle', 'sm': 0},
        ],
      );

      expect(day.total, const Duration(minutes: 90));
      expect(day.subjects.map((s) => (s.id, s.title, s.duration.inMinutes)), [
        (1, 'Maths', 60),
        (2, 'Art', 30),
      ]);
      expect(day.sessions.map((s) => (s.subjectId, s.color)), [(1, 5), (1, 5)]);
    });

    test('the larger source wins per subject', () {
      final day = parseDayLog(
        {
          'ls': [session('A', 50, 9), session('B', 5, 10)],
        },
        date: '2026-12-29',
        totals: [
          {'id': 1, 'tt': 'A', 'sm': _minutes(10)},
          {'id': 2, 'tt': 'B', 'sm': _minutes(25)},
        ],
      );
      expect(day.subjects.map((s) => s.duration.inMinutes), [50, 25]);
    });

    test('a subject id on a session beats its old title', () {
      final day = parseDayLog(
        {
          'ls': [
            {...session('Old name', 30, 9), 'subject_id': 4},
          ],
        },
        date: '2026-12-29',
        totals: [
          {'id': 4, 'tt': 'New name', 'sm': _minutes(30)},
        ],
      );
      expect(day.subjects.single.title, 'New name');
      expect(day.total, const Duration(minutes: 30));
    });

    test('colours come from subject books, sessions oldest first', () {
      final day = parseDayLog(
        {
          'ls': [session('A', 1, 12), session('A', 1, 8)],
        },
        date: '2026-12-29',
        lookup: [
          {'t': 'A', 'c': 77},
        ],
      );
      expect(day.sessions.map((s) => s.start.hour), [8, 12]);
      expect(day.subjects.single.color, 77);
    });

    test('malformed items are skipped, not fatal', () {
      final day = parseDayLog(
        {
          'ls': [
            'junk',
            null,
            {'sb': 'A', 'sm': -5},
            {'sb': 'A', 'sm': _minutes(3), 'st': 'bad', 'extra': 1},
          ],
        },
        date: '2026-12-29',
        totals: 'not a list',
      );
      expect(day.sessions, isEmpty);
      expect(day.total, const Duration(minutes: 3));
    });

    test('running state: is, then the profile, then start after stop', () {
      final dl = {'st': _iso(14), 'sp': _iso(13)};

      final inferred = parseDayLog(dl, date: 'd', now: now);
      expect(inferred.isStudying, isTrue);
      expect(inferred.activeSince!.hour, 14);
      expect(inferred.lastStoppedAt!.hour, 13);

      expect(parseDayLog(dl, date: 'd').isStudying, isFalse);
      expect(
        parseDayLog({...dl, 'is': false}, date: 'd', now: now).isStudying,
        isFalse,
      );
      final fromProfile = parseDayLog(
        dl,
        date: 'd',
        profile: {'is': true, 'sb': 'A'},
      );
      expect(fromProfile.isStudying, isTrue);
      expect(fromProfile.activeSubject, 'A');
      expect(
        parseDayLog(
          {'st': _iso(12), 'sp': _iso(13)},
          date: 'd',
          now: now,
        ).isStudying,
        isFalse,
      );
    });
  });

  group('account', () {
    Map<String, dynamic> payload(String dlDate) => {
      'id': '5',
      'n': 'Sam',
      'ci': 3,
      'coid': '23',
      'ss': [
        {'id': 2, 'tt': 'B', 'or': 2, 'sm': _minutes(5)},
        {'id': 1, 'tt': 'A', 'or': 1, 'ia': true},
        {'id': 3, 'tt': 'Gone', 'dl': true},
        {'tt': 'No id'},
      ],
      'dl': {'dt': dlDate, 'sm': _minutes(5)},
    };

    test('parses profile, subjects and today', () {
      final account = parseAccount(payload('2026-12-29'), now: now)!;
      expect(account.profile.id, 5);
      expect(account.profile.countryId, 23);
      expect(account.subjects.map((s) => (s.title, s.archived)), [
        ('A', true),
        ('B', false),
      ]);
      expect(account.today!.total, const Duration(minutes: 5));
    });

    test('a stale day log is not today', () {
      expect(parseAccount(payload('2026-12-20'), now: now)!.today, isNull);
    });

    test('needs an id and a subject list', () {
      final json = payload('2026-12-29')..remove('id');
      expect(parseAccount(json, now: now), isNull);
      expect(parseAccount(json, now: now, fallbackUserId: 9)!.profile.id, 9);
      expect(parseAccount({'id': 1}, now: now), isNull);
    });
  });

  test('range groups by day, inside the requested dates', () {
    final days = parseRange(
      {
        'ls': [
          {
            'dt': '2026-12-2',
            'ls': [session('A', 10, 9)],
          },
          {'dt': '2026-12-01', 'sm': _minutes(7)},
          {
            'dt': '2026-12-02',
            'ls': [session('A', 5, 11)],
          },
          {'dt': '2026-12-03', 'ls': []},
          {'dt': '2026-11-30', 'sm': 1},
          {'no': 'date'},
        ],
        'ss': [
          {'id': 1, 'tt': 'A', 'co': 9, 'sm': _minutes(600)},
        ],
      },
      from: '2026-12-01',
      to: '2026-12-31',
    );
    expect(days.map((d) => (d.date, d.total.inMinutes)), [
      ('2026-12-01', 7),
      ('2026-12-02', 15),
    ]);
    expect(days.last.subjects.single.id, 1);
  });

  test('groups, members and rank entries', () {
    final group = parseGroup({
      'id': 1,
      't': 'G',
      'jc': 2,
      'mc': 6,
      'gt': 4,
      'sn': '',
    })!;
    expect((group.memberCount, group.capacity, group.notice), (2, 6, null));
    expect(group.goal, const Duration(hours: 4));
    expect(parseGroup({'id': 1}), isNull);

    final idle = parseMember({
      'ud': 1,
      'n': 'N',
      'dl': {'is': false, 'st': _iso(9)},
    })!;
    expect((idle.isStudying, idle.activeSince), (false, null));
    expect(parseMember({'n': 'nobody'}), isNull);

    final entry = parseRankEntry(
      {'ud': 3, 'n': 'N', 'sd': 279},
      position: 4,
      myId: 3,
    )!;
    expect(
      (entry.position, entry.studied, entry.isMe),
      (4, Duration.zero, true),
    );
  });

  test('d-days need a date', () {
    final dDay = parseDDay({'id': 1, 'tt': 'T', 'dt': '2026-12-01'})!;
    expect(dDay.date, DateTime(2026, 12));
    expect(parseDDay({'id': 1, 'tt': 'T'}), isNull);
  });

  test('todos fall on their study day', () {
    final late = parseTodo({
      'id': 1,
      't': 'x',
      'sa': _iso(4),
      's': null,
    }, resetHour: 5)!;
    expect((late.date, late.done), ('2026-12-28', false));

    final allDay = parseTodo({
      'id': 2,
      'sa': '2026-12-29T00:00:00Z',
      'ad': true,
      's': 1,
    }, resetHour: 5)!;
    expect((allDay.date, allDay.done), ('2026-12-29', true));

    expect(parseTodo({'id': 3}, resetHour: 5), isNull);
    expect(
      parseTodo({'id': 4, 'sa': _iso(9), 'dl': true}, resetHour: 5),
      isNull,
    );
  });
}
