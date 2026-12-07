import 'erp.dart';

class Circular {
  const Circular(this.title, this.department, this.date, this.url);
  final String title;
  final String department;
  final String date;
  final String? url;

  factory Circular.fromJson(Json data) => Circular(
    data['title']?.toString() ?? '',
    data['department']?.toString() ?? '',
    data['date']?.toString() ?? '',
    data['url']?.toString(),
  );

  Json toJson() => {
    'title': title,
    'department': department,
    'date': date,
    'url': url,
  };
}
