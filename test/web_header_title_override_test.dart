import 'package:evergreen/web/widgets/web_header_actions.dart';
import 'package:flutter_test/flutter_test.dart';

void _noop() {}

void main() {
  // The shared notifier lets an edit screen replace the module-frame heading
  // (e.g. "Update Equipment") and falls back to the route title when cleared.
  test('title override survives action updates on the same page', () {
    final notifier = WebHeaderActionsNotifier();

    notifier.setActions(
      [WebHeaderAction(label: 'Update', onPressed: _noop)],
      pageKey: 'page-1',
    );
    notifier.setTitle('Update Equipment', pageKey: 'page-1');

    // A rebuild that re-registers actions must not drop the heading.
    notifier.setActions(
      [WebHeaderAction(label: 'Update', onPressed: _noop)],
      pageKey: 'page-1',
    );

    expect(notifier.pageTitle, 'Update Equipment');
    expect(notifier.actions.single.label, 'Update');
  });

  test('clearing the override falls back to the route title', () {
    final notifier = WebHeaderActionsNotifier();
    notifier.setTitle('Update Task', pageKey: 'page-1');

    notifier.setTitle(null, pageKey: 'page-1');

    expect(notifier.pageTitle, isNull);
  });

  test('route changes clear the override; other pages keep theirs', () {
    final notifier = WebHeaderActionsNotifier();

    notifier.setTitle('Update Equipment', pageKey: 'equipment-edit');
    notifier.clearActions(pageKey: 'company-edit');
    expect(notifier.pageTitle, 'Update Equipment');

    notifier.clearActions();
    expect(notifier.pageTitle, isNull);
    expect(notifier.actions, isEmpty);
  });
}
