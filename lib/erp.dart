import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;
Json object(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
List<Json> rows(dynamic value) =>
    value is List ? value.whereType<Map>().map(object).toList() : [];
int count(dynamic value) => num.tryParse(value?.toString() ?? '')?.toInt() ?? 0;
String textOf(Json source, List<String> keys, [String fallback = '']) {
  for (final key in keys) {
    final value = source[key]?.toString().trim();
    if (value != null && value.isNotEmpty) return value;
  }
  return fallback;
}

class Student {
  Student(this.fields);
  final Json fields;
  late final Json details = _details();
  late final String firstName = value(['firstName'], 'Student');
  late final String name = [
    'firstName',
    'middleName',
    'lastName',
  ].map((key) => value([key])).where((part) => part.isNotEmpty).join(' ');
  String value(List<String> keys, [String fallback = '']) =>
      textOf(fields, keys, textOf(details, keys, fallback));
  Json _details() {
    final value = fields['userDetails'];
    try {
      return object(value is String ? jsonDecode(value) : value);
    } on FormatException {
      return {};
    }
  }
}

double? _markNumber(Object? value) {
  final parsed = double.tryParse(value?.toString().trim() ?? '');
  return parsed != null && parsed.isFinite && parsed >= 0 ? parsed : null;
}

class SubjectMark {
  const SubjectMark(
    this.name,
    this.code,
    this.score,
    this.maximum, {
    this.status = '',
  });

  factory SubjectMark.fromJson(Json row) {
    final rawScore = textOf(row, ['score', 'Score']);
    final score = _markNumber(rawScore);
    final status = textOf(row, [
      'status',
      'Status',
      'scoreStatus',
      'ScoreStatus',
    ]);
    final absent = RegExp(r'^(AB|absent)(?:\s*,|$)', caseSensitive: false);
    final isAbsent = row['isAbsent'] == true || row['IsAbsent'] == true;
    final label = isAbsent && status.isEmpty
        ? 'Absent'
        : score == null && rawScore.isNotEmpty
        ? rawScore
        : status;
    return SubjectMark(
      textOf(row, ['subjectName', 'SubjectName'], 'Unnamed subject'),
      textOf(row, ['subjectCode', 'SubjectCode', 'code', 'Code']),
      isAbsent || (score == 0 && absent.hasMatch(label)) ? null : score,
      _markNumber(textOf(row, ['maxScore', 'MaxScore'])),
      status: label,
    );
  }

  final String name;
  final String code;
  final double? score;
  final double? maximum;
  final String status;
}

class ExamMarks {
  const ExamMarks(
    this.name,
    this.subjects, {
    this.examId = '',
    this.semester = '',
    this.hasInvalidScores = false,
    this.total,
    this.maximum,
    this.erpTotal,
    this.erpMaximum,
  });

  factory ExamMarks.fromJson(Json row) {
    final name = textOf(row, ['examName', 'ExamName'], 'Exam');
    final examId = textOf(row, ['examId', 'ExamId']);
    final semester = textOf(row, [
      'semester',
      'Semester',
      'semesterName',
      'SemesterName',
    ]);
    final subjects = rows(
      row['subjects'] ?? row['Subjects'],
    ).map(SubjectMark.fromJson).toList();
    final reported = _markNumber(textOf(row, ['totalScore', 'TotalScore']));
    final limit = _markNumber(textOf(row, ['totalMaxScore', 'TotalMaxScore']));
    final scores = subjects.map((subject) => subject.score).whereType<double>();
    final names = subjects.map(
      (subject) => subject.name.toLowerCase().replaceAll(RegExp(r'\s+'), ' '),
    );
    final repeated =
        scores.length >= 3 &&
        scores.first > 0 &&
        scores.toSet().length == 1 &&
        names.toSet().length < subjects.length;
    final outOfRange = subjects.any(
      (subject) =>
          subject.score != null &&
          subject.maximum != null &&
          subject.score! > subject.maximum!,
    );
    if (repeated ||
        outOfRange ||
        (reported != null && limit != null && reported > limit)) {
      return ExamMarks(
        name,
        subjects,
        examId: examId,
        semester: semester,
        hasInvalidScores: true,
      );
    }
    final absent = RegExp(r'^(AB|absent)(?:\s*,|$)', caseSensitive: false);
    final complete =
        subjects.isNotEmpty &&
        subjects.every((subject) {
          final maximum = subject.maximum;
          if (maximum == null || maximum <= 0) return false;
          final score = subject.score;
          return score == null
              ? absent.hasMatch(subject.status)
              : score >= 0 && score <= maximum;
        });
    if (!complete) {
      return ExamMarks(
        name,
        subjects,
        examId: examId,
        semester: semester,
        total: reported,
        maximum: limit,
      );
    }
    return ExamMarks(
      name,
      subjects,
      examId: examId,
      semester: semester,
      total: subjects.fold<double>(
        0,
        (sum, subject) => sum + (subject.score ?? 0),
      ),
      maximum: subjects.fold<double>(
        0,
        (sum, subject) => sum + subject.maximum!,
      ),
      erpTotal: reported,
      erpMaximum: limit,
    );
  }

  final String name;
  final List<SubjectMark> subjects;
  final String examId;
  final bool hasInvalidScores;
  final String semester;
  (String, String, String) get identity => (examId, semester, name);
  final double? total;
  final double? maximum;
  final double? erpTotal;
  final double? erpMaximum;

  bool get differsFromErp =>
      (erpTotal != null &&
          (total == null || (erpTotal! - total!).abs() > 0.000001)) ||
      (erpMaximum != null &&
          (maximum == null || (erpMaximum! - maximum!).abs() > 0.000001));

  double? get percent {
    final score = total;
    final maxScore = maximum;
    return score != null && maxScore != null && maxScore > 0
        ? score * 100 / maxScore
        : null;
  }
}

class CourseAttendance {
  const CourseAttendance({
    required this.name,
    required this.code,
    required this.id,
    required this.present,
    required this.total,
    this.extraPresent = 0,
    this.extraTotal = 0,
  });
  final String name;
  final String code;
  final int id;
  final int present;
  final int total;
  final int extraPresent;
  final int extraTotal;
  double get percent => forecast(0, 0);
  double forecast(int going, int missing) {
    final classes = total + going + missing;
    return classes == 0 ? 0 : (present + going) * 100 / classes;
  }

  int get toTarget => math.max(0, 3 * total - 4 * present);
  int get canMiss => math.max(0, (4 * present) ~/ 3 - total);

  factory CourseAttendance.fromJson(Json row) {
    final present = math.max(
      0,
      count(
        textOf(row, [
          'presentLeactures',
          'presentLectures',
          'attendedClasses',
          'attended_classes',
          'AttendedClasses',
          'present',
          'Present',
          'attendedLectures',
          'AttendedLectures',
        ]),
      ),
    );
    final total = math.max(
      present,
      count(
        textOf(row, [
          'totalLeactures',
          'totalClasses',
          'total_classes',
          'TotalClasses',
          'total',
          'Total',
          'totalLectures',
          'TotalLectures',
        ]),
      ),
    );
    return CourseAttendance(
      id: count(row['id'] ?? row['subjectId']),
      name: textOf(row, [
        'name',
        'subjectName',
        'subject_name',
        'SubjectName',
        'Name',
      ], 'Unnamed subject'),
      code: textOf(row, [
        'code',
        'subjectCode',
        'subject_code',
        'SubjectCode',
        'Code',
      ]),
      present: present,
      total: total,
      extraPresent: count(row['presentInExtraLeactureForSubject']),
      extraTotal: count(row['totalExtraLeactureForSubject']),
    );
  }
}

class ClassRecord {
  ClassRecord(Json row, {required this.extra})
    : date = DateTime.tryParse(row['absentDate']?.toString() ?? ''),
      subject = row['subjectName']?.toString() ?? '',
      subjectId = count(row['subjectId']),
      absent = const [
        'true',
        '1',
      ].contains(row['isAbsent']?.toString().toLowerCase()),
      note = row['comment']?.toString() ?? '';
  final DateTime? date;
  final String subject;
  final int subjectId;
  final bool absent;
  final bool extra;
  final String note;
  bool belongsTo(CourseAttendance course) =>
      (subjectId > 0 && course.id > 0 && course.id == subjectId) ||
      subject.trim().toLowerCase() == course.name.trim().toLowerCase();
}

class Attendance {
  const Attendance(
    this.courses,
    this.records,
    this.overall, {
    this.partial = false,
  });
  final List<CourseAttendance> courses;
  final List<ClassRecord> records;
  final CourseAttendance overall;
  final bool partial;

  factory Attendance.read(
    Json detail,
    List<Json> fallback, {
    bool partial = false,
  }) {
    final data = object(detail['stdSubAtdDetails']);
    final studentRows = rows(data['studentSubjectAttendance']);
    var subjects = rows(data['subjects']);
    if (subjects.isEmpty && studentRows.isNotEmpty) {
      subjects = rows(studentRows.first['subjects']);
    }
    if (subjects.isEmpty) subjects = fallback;
    final courses = subjects.map(CourseAttendance.fromJson).toList();
    final present = data['overallPresent'] ?? detail['overallPresent'];
    final total = data['overallLecture'] ?? detail['overallLecture'];
    final summedTotal = courses.fold(0, (sum, course) => sum + course.total);
    final summedPresent = courses.fold(
      0,
      (sum, course) => sum + course.present,
    );
    final overallPresent = count(total) > 0 ? count(present) : summedPresent;
    final overall = CourseAttendance(
      name: 'Overall',
      code: '',
      id: 0,
      present: overallPresent,
      total: count(total) > 0
          ? math.max(count(total), overallPresent)
          : summedTotal,
      extraPresent: count(detail['overallRemidialClass']),
      extraTotal: count(detail['overallRemidialTotalClass']),
    );
    final records =
        [
          ...rows(
            detail['attendanceData'],
          ).map((r) => ClassRecord(r, extra: false)),
          ...rows(
            detail['extraLectures'],
          ).map((r) => ClassRecord(r, extra: true)),
        ]..sort(
          (a, b) =>
              (b.date ?? DateTime(1900)).compareTo(a.date ?? DateTime(1900)),
        );
    return Attendance(courses, records, overall, partial: partial);
  }
}

class ErpError implements Exception {
  const ErpError(this.message, {this.status});
  final String message;
  final int? status;
  bool get isAccessDenied => status == 401 || status == 403;
  @override
  String toString() => message;
}

class ErpAuthenticatorRequired implements Exception {
  const ErpAuthenticatorRequired();
}

class Erp {
  Erp({http.Client? client, FlutterSecureStorage? storage})
    : _http = client ?? http.Client(),
      _storage = storage ?? const FlutterSecureStorage();

  final http.Client _http;
  final FlutterSecureStorage _storage;
  static const _key = 'campus_desk_erp_session';
  static const portalUrl = 'https://erp.akgec.ac.in';
  static const examReportUrl = '$portalUrl/examination/student-dashboard';
  Json? _session;
  ({Json token, bool remember})? _pending;
  int _failedVerifications = 0;
  bool _remember = false;
  Student? student;

  int get _userId => count(_session?['X-UserId']);
  int get accountId => _userId;
  bool get isSignedIn =>
      _userId > 0 && textOf(_session ?? {}, ['access_token']).isNotEmpty;
  bool get awaitingVerification => _pending != null;

  Map<String, String> _headersFor(Json session) => {
    'Accept': 'application/json, text/plain, */*',
    'X-WB': '1',
    'X-RX': session['X-RX']?.toString() ?? '1',
    'X-ContextId': session['X-ContextId']?.toString() ?? '194',
    'X-UserId': session['X-UserId'].toString(),
    'Authorization': 'Bearer ${session['access_token']}',
    if (session['X_Token'] != null) 'X_Token': session['X_Token'].toString(),
    if (session['SessionId'] != null)
      'SessionId': session['SessionId'].toString(),
  };

  void cancelVerification() {
    _pending = null;
    _failedVerifications = 0;
  }

  dynamic _read(http.Response response, {bool signingIn = false}) {
    final status = response.statusCode;
    if (status < 200 || status >= 300) {
      final message = switch (status) {
        400 || 401 || 403 when signingIn =>
          'AKGEC ERP rejected the sign-in (HTTP $status). Check your account details or try the official ERP.',
        401 => 'Your ERP session needs renewal. Sign in again.',
        403 => 'AKGEC ERP denied access to this request (HTTP 403).',
        429 =>
          'AKGEC ERP is receiving too many requests. Wait before trying again.',
        >= 500 when signingIn =>
          'The AKGEC ERP sign-in service returned HTTP $status. Try again later or open the official ERP.',
        >= 500 =>
          'The AKGEC ERP data service returned HTTP $status. Try again later.',
        _ => 'AKGEC ERP returned HTTP $status. Try again.',
      };
      throw ErpError(message, status: status);
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw ErpError(
        signingIn
            ? 'AKGEC ERP returned an unreadable sign-in response. Try the official ERP.'
            : 'AKGEC ERP returned unreadable data. Try again later.',
      );
    }
  }

  // The ERP data endpoints can return HTTP 500 with Dart's default User-Agent.
  Map<String, String> _dataHeaders(Json session) => _headersFor(session)
    ..['User-Agent'] =
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36';

  Future<dynamic> _get(String path, Map<String, String> query) async {
    final uri = Uri.parse('$portalUrl$path').replace(queryParameters: query);
    return _read(
      await _http
          .get(uri, headers: _dataHeaders(_session ?? {}))
          .timeout(const Duration(seconds: 20)),
    );
  }

  Future<void> signIn(
    String username,
    String password, {
    required bool remember,
  }) async {
    cancelVerification();
    final response = await _http
        .post(
          Uri.parse('$portalUrl/Token'),
          headers: {
            'Accept': '*/*',
            'X-Requested-With': 'XMLHttpRequest',
            'Origin': portalUrl,
            'Referer': '$portalUrl/',
          },
          body: {
            'grant_type': 'password',
            'username': username,
            'password': password,
            'remember': remember.toString(),
          },
        )
        .timeout(const Duration(seconds: 20));
    final token = object(_read(response, signingIn: true));
    if (token['totp_status'] == 'setup_required') {
      throw const ErpError(
        'Set up your authenticator on the official ERP, then return to CampusDesk.',
      );
    }
    if (count(token['X-UserId']) <= 0 ||
        textOf(token, ['access_token']).isEmpty) {
      throw const ErpError('The ERP did not return a student session.');
    }
    if (token['totp_status'] == 'required') {
      _pending = (token: token, remember: remember);
      throw const ErpAuthenticatorRequired();
    }
    await _finishSignIn(token, remember);
  }

  Future<void> verifyAuthenticator(String code) async {
    final challenge = _pending;
    if (challenge == null) {
      throw const ErpError('Start again from the ERP sign-in screen.');
    }
    final request =
        http.Request('POST', Uri.parse('$portalUrl/api/Totp/Validate'))
          ..followRedirects = false
          ..headers.addAll(_headersFor(challenge.token))
          ..headers['Content-Type'] = 'application/json'
          ..body = jsonEncode({'Code': code});
    final response = await _http
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 20));
    final status = response.statusCode;
    if (!identical(challenge.token, _pending?.token)) return;
    if (status == 429) {
      cancelVerification();
      throw const ErpError(
        'AKGEC ERP is receiving too many requests. Wait before signing in again.',
      );
    }
    if (status >= 500) {
      throw ErpError(
        'The ERP verification service returned HTTP $status. Try again later.',
      );
    }
    if (status < 200 || status >= 300) {
      _failedVerifications++;
      if (_failedVerifications >= 3) {
        cancelVerification();
        throw const ErpError(
          'Too many unsuccessful verification attempts. Start again from sign-in.',
        );
      }
      throw const ErpError(
        'AKGEC ERP could not verify that entry. Check it and try again.',
      );
    }
    cancelVerification();
    await _finishSignIn(challenge.token, challenge.remember);
  }

  Future<void> _finishSignIn(Json token, bool remember) async {
    _session = token;
    _remember = remember;
    student = null;
    try {
      await _loadProfileAfterAuthentication();
      await _saveSession();
    } catch (_) {
      _session = null;
      student = null;
      _remember = false;
      rethrow;
    }
  }

  Future<void> _saveSession() {
    return _remember
        ? _storage.write(
            key: _key,
            value: jsonEncode({
              'token': _session,
              'profile': student?.fields,
              'verified': true,
            }),
          )
        : _storage.delete(key: _key);
  }

  Future<void> restore() async {
    final stored = await _storage.read(key: _key);
    if (stored == null) return;
    try {
      final cached = object(jsonDecode(stored));
      _session = object(cached['token']);
      final authenticatorStatus = _session?['totp_status'];
      if (!isSignedIn ||
          authenticatorStatus == 'setup_required' ||
          (authenticatorStatus == 'required' && cached['verified'] != true)) {
        await signOut();
        return;
      }
      _remember = true;
      final profile = object(cached['profile']);
      if (profile.isNotEmpty) student = Student(profile);
      await _loadProfileAfterAuthentication();
    } on ErpError catch (error) {
      if (error.isAccessDenied) await signOut();
    } on FormatException {
      await signOut();
    }
  }

  Future<void> _loadProfileAfterAuthentication() async {
    try {
      await _fetchProfile();
    } on ErpError catch (error) {
      if (error.isAccessDenied) rethrow;
    } on TimeoutException {
      // Keep the authenticated session while the profile service is delayed.
    } on http.ClientException {
      // The user can retry loading the profile without signing in again.
    }
  }

  Future<void> refreshProfile() async {
    await _fetchProfile();
    if (isSignedIn && _remember) await _saveSession();
  }

  Future<void> _fetchProfile() async {
    if (!isSignedIn) throw const ErpError('Sign in to load your profile.');
    final session = _session;
    final id = _userId.toString();
    Future<({Json data, Exception? failure})> readProfile(
      String path,
      Map<String, String> query,
    ) async {
      try {
        return (data: object(await _get(path, query)), failure: null);
      } on Exception catch (error) {
        return (data: <String, dynamic>{}, failure: error);
      }
    }

    final primary = await readProfile('/api/User', {
      'Id': id,
      'val': '0',
      'val1': '0',
      'val2': '0',
      'val3': '0',
    });
    if (!identical(session, _session)) return;
    if (primary.failure case final ErpError error when error.isAccessDenied) {
      throw error;
    }
    final current = await readProfile('/api/User/GetByUserId/$id', {'y': '0'});
    if (!identical(session, _session)) return;
    final raw = primary.data;
    final latest = current.data;
    if (raw.isEmpty && latest.isEmpty) {
      if (current.failure case final ErpError error when error.isAccessDenied) {
        throw error;
      }
      throw primary.failure ??
          current.failure ??
          const ErpError('AKGEC ERP has not returned your profile yet.');
    }
    if (raw.isEmpty) {
      student = Student({...?student?.fields, ...latest});
      return;
    }
    for (final field in ['semester', 'sectionName']) {
      if (latest[field] != null) raw[field] = latest[field];
    }
    student = Student(raw);
  }

  Future<void> signOut() async {
    await _storage.delete(key: _key);
    _session = null;
    student = null;
    _remember = false;
    cancelVerification();
  }

  Future<List<ExamMarks>> examMarks() async {
    final session = _session;
    if (session == null || !isSignedIn) {
      throw const ErpError('Sign in to load your internal marks.');
    }
    final uri = Uri.parse(
      '$portalUrl/api/StudentExamDashboard/GetDashboardData',
    ).replace(queryParameters: {'studentUserId': _userId.toString()});
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers.addAll(_dataHeaders(session));
    final response = await _http
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 20));
    if (!identical(session, _session)) {
      throw const ErpError('Sign in again to load your internal marks.');
    }
    final data = object(_read(response));
    final exams = rows(data['exams'] ?? data['Exams']);
    final results = exams.map(ExamMarks.fromJson).toList();
    // Some dashboards repeat one value across every subject in every exam.
    final scores = results
        .expand((exam) => exam.subjects)
        .map((subject) => subject.score)
        .whereType<double>()
        .toSet();
    if (results.length > 1 &&
        scores.length == 1 &&
        scores.single > 0 &&
        results.any((exam) => exam.hasInvalidScores)) {
      return [
        for (final exam in results)
          if (exam.subjects.isEmpty)
            exam
          else
            ExamMarks(
              exam.name,
              exam.subjects,
              examId: exam.examId,
              semester: exam.semester,
              hasInvalidScores: true,
            ),
      ];
    }
    return results;
  }

  Future<Attendance> attendance() async {
    if (_session == null) {
      throw const ErpError('Sign in to load your attendance.');
    }
    final id = _userId.toString();
    final detailRequest =
        _get('/api/SubjectAttendance/GetPresentAbsentStudent', {
          'userId': id,
          'isDateWise': 'false',
          'termId': '0',
          'y': '0',
        }).then(
          (value) => (data: object(value), failure: null as Object?),
          onError: (Object error) =>
              (data: <String, dynamic>{}, failure: error),
        );
    final detail = await detailRequest;
    final detailed = Attendance.read(detail.data, []);
    if (detailed.courses.isNotEmpty) return detailed;
    try {
      final batches = rows(
        await _get('/api/SubjectAttendance', {
          'userFromClient': '0',
          'userId': id,
        }),
      )..sort((a, b) => count(b['semester']).compareTo(count(a['semester'])));
      if (batches.isEmpty) {
        if (detail.failure != null) throw detail.failure!;
        return detailed;
      }
      final raw = await _get('/api/StudentAttendance', {
        'userId': id,
        'batchId': batches.first['batchId'].toString(),
      });
      final data = object(raw);
      final subjects = raw is List
          ? rows(raw)
          : rows(
              data['subjects'] ??
                  data['Subjects'] ??
                  data['data'] ??
                  data['Data'] ??
                  data['subjectAttendance'] ??
                  data['SubjectAttendance'] ??
                  [data],
            );
      return Attendance.read(
        detail.data,
        subjects
            .where((row) => CourseAttendance.fromJson(row).total > 0)
            .toList(),
        partial: detail.failure != null,
      );
    } catch (_) {
      if (detail.failure != null) throw detail.failure!;
      rethrow;
    }
  }
}
