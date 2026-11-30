import 'package:flutter_test/flutter_test.dart';
import 'package:notlarim/data/models.dart';
import 'package:notlarim/data/util.dart';

void main() {
  test('newId PocketBase formatında', () {
    final id = newId();
    expect(id.length, 15);
    expect(RegExp(r'^[a-z0-9]{15}$').hasMatch(id), isTrue);
  });

  test('pbNow milisaniye hassasiyetinde ve geri okunabiliyor', () {
    final s = pbNow();
    expect(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3}Z$').hasMatch(s), isTrue, reason: s);
    expect(parsePbDate(s), greaterThan(0));
  });

  test('withBody diğer blokları korur', () {
    final c = {
      'v': 1,
      'blocks': [
        {'id': 'b1', 'type': 'text', 'text': 'eski'},
        {'id': 'b2', 'type': 'checklist', 'items': [{'id': 'i1', 'text': 'Süt', 'done': false}]},
      ],
    };
    final c2 = NoteContent.withBody(c, 'yeni');
    expect(NoteContent.bodyOf(c2), 'yeni');
    expect(NoteContent.blocks(c2).length, 2);
    expect(NoteContent.plainText('Başlık', c2), 'Başlık\nyeni\nSüt');
  });

  test('Note satıra yazılıp geri okunabiliyor', () {
    final n = Note(id: newId(), title: 'Deneme', modified: 5, pinned: true);
    final back = Note.fromRow(n.toRow());
    expect(back.title, 'Deneme');
    expect(back.pinned, isTrue);
    expect(back.folder, isNull);
    expect(back.dirty, isFalse); // yerel sürümde "gönderilmeyi bekliyor" kavramı yok
  });
}
