"""Behavior tests for the style scripts.

From the engineering-standards skill: https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
Change it there first, then copy it into projects.
"""
import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from style_lint import lint_sources, stage_insertions
from style_format import format_source


def rules(source, others=None, path='Example.swift'):
    return {f.rule for f in lint_sources({path:source, **(others or {})}) if f.path == path}


class StyleFlows(unittest.TestCase):
    @unittest.skipUnless(shutil.which('swiftformat'), 'SwiftFormat is not installed')
    def test_swiftformat_preserves_gaps_between_multiline_guards(self):
        source = 'func work() {\n    guard a else {\n        return\n    }\n\n    guard b else {\n        return\n    }\n}\n'
        config = Path(__file__).resolve().parents[1] / 'swiftformat'
        result = subprocess.run(['swiftformat', 'stdin', '--config', str(config)], input=source,
                                text=True, capture_output=True, check=True)
        self.assertEqual(source, result.stdout)

    def test_comments_strings_raw_multiline_and_nested_comments_are_not_code(self):
        source = '''// default: UILabel() })
/* outer /* struct Fake { let a: A } */ default: */
let text = #"func fake(_ x: Bool) { default: }"#
let multiline = """
struct Fake { let a: A }
default:
"""
'''
        self.assertEqual(set(), rules(source))
        self.assertEqual(source, format_source(source))

    def test_long_function_final_return_formatting(self):
        source = 'func work() {\n' + '    step()\n'*8 + '    return result\n}\n'
        result = format_source(source)
        self.assertIn('step()\n\n    return',result)
        self.assertEqual(result,format_source(result))

    def test_trivial_accessor_and_nested_return_are_unchanged(self):
        for source in ['func get() {\n    return value\n}\n', 'func get() {\n    if ready {\n        a()\n        b()\n        return value\n    }\n}\n']:
            self.assertEqual(source,format_source(source))

    def test_guard_gap_is_added_without_gap_before_scope_close(self):
        source = 'func get() {\n    guard ready else {\n        return\n    }\n    work()\n}\n'
        result = format_source(source)
        self.assertIn('}\n\n    work()',result)
        self.assertEqual(result,format_source(result))

    def test_consecutive_guards_remain_one_stage(self):
        source = 'func work() {\n    guard a else {\n        return\n    }\n    guard b else {\n        return\n    }\n}\n'
        self.assertEqual(source, format_source(source))

    def test_literal_properties_sort_inside_group_only(self):
        source = 'struct Example {\n    let longer = 12\n    let a = 1\n\n    let z = 2\n}\n'
        self.assertIn('property-order',rules(source))
        result = format_source(source)
        self.assertIn('let a = 1\n    let longer = 12\n\n    let z',result)
        self.assertEqual(result,format_source(result))

    def test_property_order_uses_name_length_then_name_not_declaration_length(self):
        for first, second in [
            ('let category: String', 'let entryCount: Int'),
            ('let aa: String', 'let bb: Int'),
        ]:
            with self.subTest(first=first, second=second):
                ordered = f'struct Example {{\n    {first}\n    {second}\n}}\n'
                reversed_source = f'struct Example {{\n    {second}\n    {first}\n}}\n'
                self.assertNotIn('property-order', rules(ordered))
                findings = [f for f in lint_sources({'Example.swift': reversed_source}) if f.rule == 'property-order']
                self.assertEqual([(2, 'Order this group by name length, then alphabetically; injected properties first and natural pairs together.')], [(f.line, f.message) for f in findings])
                self.assertEqual(ordered, format_source(ordered))
                self.assertEqual(reversed_source, format_source(reversed_source))

    def test_literal_property_fix_uses_name_length_then_name_and_passes_lint(self):
        for first, second in [
            ('let category = 123456789', 'let entryCount = 1'),
            ('let aa = 123456789', 'let bb = 1'),
        ]:
            with self.subTest(first=first, second=second):
                ordered = f'struct Example {{\n    {first}\n    {second}\n}}\n'
                source = f'struct Example {{\n    {second}\n    {first}\n}}\n'
                self.assertIn('property-order', rules(source))
                result = format_source(source)
                self.assertEqual(ordered, result)
                self.assertNotIn('property-order', rules(result))
                self.assertEqual(result, format_source(result))

    def test_dependencies_side_effects_attributes_comments_and_locals_are_preserved(self):
        for body in ['    let longer = make()\n    let a = 1', '    let longer = 1\n    let a = longer', '    @Published\n    var longer = 1\n    var a = 2', '    // Reason belongs to longer.\n    let longer = 1\n    let a = 2']:
            source = 'struct Example {\n'+body+'\n}\n'
            self.assertEqual(source,format_source(source))
        source='func work() {\n    let longer = 1\n    let a = 2\n}\n'
        self.assertNotIn('property-order',rules(source))
        self.assertEqual(source,format_source(source))

    def test_uninitialized_fields_are_detected_but_not_reordered(self):
        source='struct Example {\n    let longer: Int\n    let a: Int\n}\n'
        self.assertIn('property-order',rules(source))
        self.assertEqual(source,format_source(source))

    def test_initializer_checks_parameters_and_assignments(self):
        source='struct Example {\n    let a: Int\n    let longer: Int\n    init(longer: Int, a: Int) {\n        self.longer = longer\n        self.a = a\n    }\n}\n'
        self.assertIn('init-order',rules(source))
        self.assertNotIn('init-order', rules(source.replace('init(longer: Int, a: Int)','init(a: Int, longer: Int)').replace('self.longer = longer\n        self.a = a','self.a = a\n        self.longer = longer')))

    def test_owned_unlabeled_parameters_but_not_framework_overrides(self):
        self.assertIn('unlabeled',rules('func own(_ value: Int) {}'))
        self.assertIn('unlabeled',rules('init(_ value: Int) {}'))
        for signature in ['override func own(_ value: Int) {}','func tableView(_ table: UITableView) {}']:
            self.assertNotIn('unlabeled',rules(signature))

    def test_bool_literal_call_in_production_only(self):
        source='func run(slow: Bool) {}'
        self.assertIn('bool-param',rules(source,{'Caller.swift':'run(slow: true)'}))
        self.assertNotIn('bool-param',rules(source,{'Tests/Caller.swift':'run(slow: true)'}))

    def test_same_file_constructor_order(self):
        source = 'struct Example {\n    let a: Int\n    let b: Int\n    init(a: Int, b: Int) {}\n}\nlet x = Example(b: 2, a: 1)\n'
        self.assertIn('init-order', rules(source))
        self.assertNotIn('init-order', rules(source.replace('Example(b: 2, a: 1)', 'Example(a: 1, b: 2)')))

    def test_subview_suffixes(self):
        for kind,suffix in [('UILabel','Label'),('UITextView','TextView'),('UITableView','TableView'),('UIScrollView','ScrollView')]:
            self.assertIn('subview-suffix',rules(f'let content = {kind}()'))
            self.assertNotIn('subview-suffix',rules(f'let content{suffix} = {kind}()'))

    def test_review_only_patterns(self):
        source='func work() {\n    if controller?\n        .isLeaving == true {\n    }\n    switch state {\n    default: break\n    }\n    call({\n    })\n}\n'
        self.assertTrue({'split-condition','stacked-closings'} <= rules(source))

    def test_simple_type_expansion_and_complex_type_preservation(self):
        source='struct Example { let a: Int }\n'
        self.assertIn('one-line-type-body',rules(source))
        self.assertEqual('struct Example {\n    let a: Int\n}\n',format_source(source))
        complex_source='struct Example { let text = "}" }\n'
        self.assertEqual(complex_source,format_source(complex_source))

    def test_repeated_layout_numbers_only_in_ui_production(self):
        source='import UIKit\nlet a = 44\nlet b = 44\n'
        self.assertIn('layout-constants',rules(source))
        self.assertNotIn('layout-constants',rules(source,path='Tests/Example.swift'))
        self.assertNotIn('layout-constants',rules(source.replace('import UIKit','')))

    def test_member_template_inversions_are_detected_without_formatting(self):
        for body in [
            '    func act() {}\n    init() {}',
            '    func viewDidLoad() {}\n    deinit {}',
            '    func act() {}\n    override func viewDidDisappear(animated: Bool) {}',
            '    deinit {}\n    init() {}',
        ]:
            source = 'class Screen {\n'+body+'\n}\n'
            findings = [f for f in lint_sources({'Screen.swift': source}) if f.rule == 'member-order']
            self.assertTrue(findings, body)
            self.assertEqual(3, findings[0].line)
            self.assertEqual(source, format_source(source))

    def test_member_template_accepts_groups_and_ignores_nested_local_methods(self):
        source = '''class Screen {
    init() {}
    deinit {}
    override func viewDidLoad() {}
    func act() {
        func local() {}
    }
    private func helper() {}
    class func factory() {}
}
extension Screen: UITableViewDelegate {
    func tableView(_ table: UITableView) {}
}
'''
        self.assertNotIn('member-order', rules(source))
        nested = '''class Outer {
    func act() {}
    class Inner {
        init() {}
        deinit {}
        func act() {}
    }
}
'''
        self.assertNotIn('member-order', rules(nested))

    def test_protocol_callbacks_and_early_conformance_extension_are_detected(self):
        inline = 'class Screen: UITableViewDelegate {\n    func tableView(_ table: UITableView) {}\n}\n'
        self.assertIn('member-order', rules(inline))
        early = 'extension Screen: UITableViewDelegate {\n    func tableView(_ table: UITableView) {}\n}\nclass Screen {}\n'
        self.assertIn('member-order', rules(early))
        self.assertEqual(early, format_source(early))

    def test_member_order_ignores_fake_declarations_in_comments_and_strings(self):
        source = '''class Screen {
    func act() {}
    // init() {}
    let description = "deinit {}"
}
'''
        self.assertNotIn('member-order', rules(source))

    def test_framework_exceptions_share_callback_names(self):
        for name in ('sceneDidDisconnect', 'numberOfSections', 'viewWillAppear', 'textViewDidEndEditing'):
            source = f'class Screen {{\n    func {name}(_ input: Int) {{}}\n}}\n'
            findings = lint_sources({'Screen.swift': source})
            self.assertFalse(any(f.rule == 'unlabeled' for f in findings))
        self.assertIn('unlabeled', rules('func owned(_ input: Int) {}'))

    def test_inline_protocol_callback_does_not_cascade_to_helpers(self):
        source = '''class Screen {
    init() {}
    func textViewDidChange(_ textView: UITextView) {}
    override func viewDidLoad() {}
    func act() {}
    private func helper() {}
}
'''
        findings = [f for f in lint_sources({'Screen.swift':source}) if f.rule == 'member-order']
        self.assertEqual([3], [f.line for f in findings])

    def test_property_groups_treat_leading_comments_consistently(self):
        from style_lint import property_groups
        source='struct Example {\n    COMMENT\n    let longer = 12\n    let a = 1\n}\n'
        ordinary=source.replace('COMMENT','// Group reason.')
        directive=source.replace('COMMENT','// stylelint:disable:next property-order - Group reason.')
        self.assertEqual(list(property_groups(ordinary)),list(property_groups(directive)))
        self.assertIn('property-order',rules(ordinary))
        self.assertIn('property-order',rules(directive))
        self.assertNotIn('unused-suppression',rules(directive))
        self.assertEqual(ordinary,format_source(ordinary))
        self.assertEqual(directive,format_source(directive))
        # An intervening comment always splits groups, regardless of its content.
        middle='struct Example {\n    let before = 1\n    COMMENT\n    let longer = 12\n    let a = 1\n}\n'
        self.assertEqual(list(property_groups(middle.replace('COMMENT','// Group reason.'))),list(property_groups(middle.replace('COMMENT','// stylelint:disable:next property-order - Group reason.'))))

    def test_only_directive_trailing_comments_are_removed_for_property_order(self):
        source='struct Example {\n    let longer = 12 COMMENT\n    let a = 1\n}\n'
        self.assertIn('property-order',rules(source.replace('COMMENT','// Evaluation reason.')))
        annotated=source.replace('COMMENT','// stylelint:disable:this property-order - Group reason.')
        self.assertIn('property-order',rules(annotated))
        self.assertNotIn('unused-suppression',rules(annotated))

    def test_cli_check_is_read_only_then_fix_is_idempotent(self):
        script=Path(__file__).with_name('style_format.py')
        with tempfile.TemporaryDirectory() as directory:
            path=Path(directory)/'Example.swift'
            source='struct Example { let a: Int }\n'
            path.write_text(source)
            def run(*args):
                return subprocess.run([sys.executable,str(script),*args,str(path)],capture_output=True,text=True)
            self.assertEqual(1,run('--check').returncode)
            self.assertEqual(source,path.read_text())
            self.assertEqual(0,run().returncode)
            self.assertEqual(0,run('--check').returncode)
            missing=subprocess.run([sys.executable,str(script),str(path/'missing')],capture_output=True)
            self.assertEqual(2,missing.returncode)


    def test_stage_insertions_mirror_swift_findings(self):
        # Keep these fixtures and 1-based lines in sync with StyleLintCoreTests.
        samples = [
            ('func work() {\n    a()\n    b()\n    c()\n    return result\n}\n', {5}),
            ('func work() {\n    guard ready else {\n        return\n    }\n    act()\n}\n', {5}),
            ('func work() {\n    guard ready else {\n        return\n    }\n\n    act()\n}\n', set()),
        ]
        for source, expected in samples:
            with self.subTest(source=source):
                self.assertEqual(expected, {line + 1 for line in stage_insertions(source)})

    def test_formatter_keeps_stage_directive_attached_to_statement(self):
        for source, statement in [
            ('func work() {\n    guard ready else {\n        return\n    }\n    act()\n}\n', '    act()'),
            ('func work() {\n    a()\n    b()\n    c()\n    return result\n}\n', '    return result'),
        ]:
            directive = '    // stylelint:disable:next stage-gaps - One cohesive stage.\n'
            annotated = source.replace(statement, directive + statement)
            formatted = format_source(annotated)
            self.assertIn('\n\n' + directive + statement, formatted)
            self.assertEqual(formatted, format_source(formatted))


class NameOrderFlows(unittest.TestCase):
    def findings(self, source, rule):
        return [f for f in lint_sources({'Example.swift': source}) if f.rule == rule]

    def test_all_owned_function_kinds_use_internal_names_and_ties(self):
        for prefix in ('func', 'static func', 'class func'):
            for signature in ('work(long: Int, x: VeryLongType)',
                              'work(z: Int, a: Int)',
                              'work<T>(in records: [T], id: Int)'):
                with self.subTest(prefix=prefix, signature=signature):
                    self.assertEqual([1], [f.line for f in self.findings(prefix+' '+signature+' {}', 'param-order')])
            self.assertFalse(self.findings(prefix+' work(id: VeryLongType, in records: [Int]) {}', 'param-order'))

    def test_natural_pairs_and_one_trailing_closure(self):
        for params in ('start: Int, end: Int', 'lhs: Int, rhs: Int',
                       'min: Int, max: Int', 'from: Int, to: Int',
                       'longer: Int, go: () -> Void'):
            self.assertFalse(self.findings('func work('+params+') {}', 'param-order'))
        for params in ('end: Int, start: Int', 'rhs: Int, lhs: Int',
                       'max: Int, min: Int', 'to: Int, from: Int',
                       'longer: () -> Void, go: () -> Void',
                       'longer: Int, go: () -> Void, id: Int'):
            self.assertTrue(self.findings('func work('+params+') {}', 'param-order'))

    def test_nested_types_defaults_and_default_diagnostics_are_per_parameter(self):
        source = """func work(
    id: Dictionary<String, (Int, Int)> = [:],
    value: (Int, Int) = (1, 2),
    action: (Int, String) -> Void = { _, _ in }
) {}
"""
        self.assertFalse(self.findings(source, 'param-order'))
        findings = self.findings(source, 'no-default-params')
        self.assertEqual([2, 3, 4], [f.line for f in findings])
        self.assertTrue(all(str(f).startswith('Example.swift:') for f in findings))
        source = 'init(name: String = "a,b", value: Int = make(a: 1, b: 2)) {}'
        self.assertEqual(2, len(self.findings(source, 'no-default-params')))

    def test_generic_closure_types_and_comparison_defaults_keep_parameter_boundaries(self):
        source = 'func work(longer: Dictionary<String, (Int) -> Void>, x: Int) {}'
        self.assertTrue(self.findings(source, 'param-order'))
        source = 'func work(longer: Int, x: Dictionary<String, (Int) -> Void>) {}'
        self.assertTrue(self.findings(source, 'param-order'))
        source = 'func work(longer: Int, x: (() -> Void)?) {}'
        self.assertFalse(self.findings(source, 'param-order'))
        source = 'func work(a: Bool = (1 < 2), b: Int = 0) {}'
        self.assertEqual(2, len(self.findings(source, 'no-default-params')))

    def test_framework_fixed_signatures_and_defaults(self):
        for source in ('override func work(long: Int, a: Int) {}',
                       'func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {}',
                       'static func == (lhs: Self, rhs: Self) -> Bool { true }',
                       'init(from decoder: Decoder) {}',
                       'func encode(to encoder: Encoder) {}'):
            self.assertFalse(self.findings(source, 'param-order'))
        self.assertTrue(self.findings('override func work(long: Int = 0, a: Int) {}', 'no-default-params'))

    def test_property_type_length_is_irrelevant_and_formatter_is_idempotent(self):
        source = 'struct S {\n    let a: VeryLongType\n    let longer: Int\n}\n'
        self.assertFalse(self.findings(source, 'property-order'))
        source = 'struct S {\n    let longer = 1\n    let a = 1234567890\n}\n'
        formatted = format_source(source)
        self.assertLess(formatted.index('let a'), formatted.index('let longer'))
        self.assertEqual(formatted, format_source(formatted))
        self.assertFalse(self.findings(formatted, 'property-order'))
        pair = 'struct S {\n    let start = 0\n    let end = 1\n}\n'
        self.assertEqual(pair, format_source(pair))

    def test_groups_and_non_injected_properties(self):
        source = """struct S {
    let now: Now
    let calendar: Calendar

    let remote: Remote

    var a = 0

    init(now: Now, calendar: Calendar, remote: Remote) {
        self.now = now
        self.calendar = calendar
        self.remote = remote
    }
}
"""
        self.assertFalse(self.findings(source, 'property-order'))
        self.assertFalse(self.findings(source, 'param-order'))
        self.assertFalse(self.findings(source, 'init-order'))
        wrong = source.replace('    var a = 0\n', '').replace('    let now: Now', '    var a = 0\n\n    let now: Now')
        self.assertTrue(self.findings(wrong, 'property-order'))
        wrong = 'struct S {\n    let longer: Int\n\n    let a: Int\n}\n'
        self.assertEqual([4], [f.line for f in self.findings(wrong, 'property-order')])

    def test_init_order_uses_canonical_group_order_even_when_fields_are_wrong(self):
        source = 'struct S {\n    let longer: Int\n    let a: Int\n    init(longer: Int, a: Int) {}\n}\n'
        self.assertTrue(self.findings(source, 'param-order'))
        source = 'struct S {\n    let longer: Int\n    var a = 0\n    init(longer: Int) { self.longer = longer }\n}\n'
        self.assertFalse(self.findings(source, 'property-order'))

    def test_protocol_witness_follows_requirement_but_owned_method_is_checked(self):
        source = """protocol External {
    func deliver(longer: Int, x: Int)
}
struct S: External {
    func deliver(longer: Int, x: Int) {}
}
struct Other {
    func deliver(longer: Int, x: Int) {}
}
"""
        self.assertEqual([2, 8], [f.line for f in self.findings(source, 'param-order')])

    def test_init_calls_are_not_declarations(self):
        for receiver in ('super.', 'self.', 'Foo.', '.', 'super. /* reason */\n    '):
            source = 'class Screen {\n    init() {\n        '+receiver+'init(nibName: nil, bundle: nil)\n    }\n}\n'
            self.assertFalse(self.findings(source, 'param-order'))
            self.assertFalse(self.findings(source, 'init-order'))
        self.assertTrue(self.findings('init(longer: Int, x: Int) {}', 'param-order'))

    def test_common_delegate_signatures_preserve_framework_order(self):
        signatures = (
            'collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath)',
            'urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?)',
            'textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String)',
            'scrollView(_ scrollView: UIScrollView, willEndDragging velocity: CGPoint, targetContentOffset offset: UnsafeMutablePointer<CGPoint>)',
            'searchBar(_ searchBar: UISearchBar, textDidChange text: String)',
            'pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int)',
            'gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch)',
        )
        for signature in signatures:
            with self.subTest(signature=signature):
                source = 'func '+signature+' {}'
                self.assertFalse(self.findings(source, 'param-order'))
                self.assertFalse(self.findings(source, 'unlabeled'))

    def test_static_properties_do_not_join_instance_groups_or_move(self):
        source = 'struct S {\n    static let longConstant = 1\n    let a: Int\n    init(a: Int) { self.a = a }\n}\n'
        self.assertFalse(self.findings(source, 'property-order'))
        self.assertEqual(source, format_source(source))

    def test_annotated_typealias_closure_can_trail(self):
        for marker in ('@escaping', '@autoclosure', '@autoclosure @escaping'):
            self.assertFalse(self.findings('func work(longer: Int, go: '+marker+' Action) {}', 'param-order'))
        self.assertTrue(self.findings('func work(longer: @escaping Action, go: @escaping Action) {}', 'param-order'))

    def test_protocol_default_implementation_does_not_duplicate_requirement(self):
        source = 'protocol P {\n    func work(longer: Int, x: Int)\n}\nextension P {\n    func work(longer: Int, x: Int) {}\n}\n'
        self.assertEqual([2], [f.line for f in self.findings(source, 'param-order')])

    def test_name_ties_are_case_sensitive(self):
        self.assertFalse(self.findings('func work(A: Int, a: Int) {}', 'param-order'))
        self.assertTrue(self.findings('func work(a: Int, A: Int) {}', 'param-order'))

    def test_structure_and_layout_document_examples_obey_name_order(self):
        doc = Path(__file__).resolve().parents[2] / 'references' / 'structure.md'
        if not doc.exists():
            self.skipTest('Structure reference is available in the skills source repository only.')
        text = doc.read_text() + '\n' + doc.with_name('layout.md').read_text()
        samples = re.findall(r'```swift\n(.*?)```', text, re.S)
        samples += [snippet for snippet in re.findall(r'`([^`\n]+)`', text)
                    if snippet.startswith('func ')]
        for sample in samples:
            for rule in ('param-order', 'property-order', 'no-default-params'):
                with self.subTest(sample=sample, rule=rule):
                    self.assertFalse(self.findings(sample, rule))

    def test_test_paths_allow_defaults_but_keep_parameter_order(self):
        source = 'func fixture(longer: Int = 0, x: Int = 1, action: () -> Void = { fatalError("not implemented") }) {}'
        for path, suffix, allowed in (
            ('Sources/Example.swift', 'Tests', False),
            ('AppTests/Fixtures/Example.swift', 'Tests', True),
            ('AppUITests/Example.swift', 'Tests', True),
            ('TestsSupport/Example.swift', 'Tests', False),
            ('Tests.swift', 'Tests', False),
            ('AppSpecs/Example.swift', 'Specs', True),
            ('AppTests/Example.swift', 'Specs', False),
        ):
            with self.subTest(path=path, suffix=suffix):
                findings = lint_sources({path: source}, test_suffix=suffix)
                self.assertEqual(0 if allowed else 3, sum(f.rule == 'no-default-params' for f in findings))
                self.assertTrue(any(f.rule == 'param-order' for f in findings))

    def test_implicit_nil_class_properties_follow_init_assigned_fields(self):
        source = 'class S {\n    let dependency: Dependency\n    var action: (() -> Void)?\n    init(dependency: Dependency) { self.dependency = dependency }\n}\n'
        self.assertFalse(self.findings(source, 'property-order'))
        source = source.replace('    let dependency: Dependency\n    var action: (() -> Void)?',
                                '    var action: (() -> Void)?\n    let dependency: Dependency')
        self.assertTrue(self.findings(source, 'property-order'))

    def test_bare_init_assignments_count_but_other_types_and_methods_do_not(self):
        source = 'class S {\n    let dependency: Dependency\n    var action: (() -> Void)?\n    init(input: Dependency) { dependency = input }\n    func configure() { self.action = {} }\n    class Nested {\n        init() { self.action = {} }\n    }\n}\n'
        self.assertFalse(self.findings(source, 'property-order'))
        source = 'class S {\n    var action: (() -> Void)?\n    let dependency: Dependency\n    init(input: Dependency) { dependency = input }\n}\n'
        self.assertTrue(self.findings(source, 'property-order'))

    def test_struct_uninitialized_fields_keep_memberwise_injection_order(self):
        source = 'struct S {\n    var action: (() -> Void)?\n    let dependency: Dependency\n}\n'
        self.assertFalse(self.findings(source, 'property-order'))
        source = 'struct S {\n    let dependency: Dependency\n    var action: (() -> Void)?\n}\n'
        self.assertTrue(self.findings(source, 'property-order'))

    def test_inline_type_attributes_preserve_grouped_init_order(self):
        source = """import Foundation

@MainActor final class SummaryViewModel {
    private let log: Log
    private let now: Environment.Now
    private let scope: SessionToken
    private let client: Client
    private let renderer: Renderer
    private let resourceStore: ResourceStore

    private let onChooseItem: @MainActor (Item) -> Void
    private let onDisconnected: @MainActor () -> Void

    private(set) var state: State {
        didSet { onChange?(state) }
    }

    var onChange: (@MainActor (State) -> Void)?
    private var isStopped = false

    init(
        log: @escaping Log,
        now: @escaping Environment.Now,
        scope: SessionToken,
        client: Client,
        renderer: Renderer,
        resourceStore: ResourceStore,
        onChooseItem: @escaping @MainActor (Item) -> Void,
        onDisconnected: @escaping @MainActor () -> Void,
    ) {
        self.log = log
        self.now = now
        self.scope = scope
        self.client = client
        self.renderer = renderer
        self.resourceStore = resourceStore
        self.onChooseItem = onChooseItem
        self.onDisconnected = onDisconnected
        state = .idle
    }
}
"""
        for header in ('@MainActor final class', '@MainActor public final class',
                       '@Observable final class', '@available(iOS 17, *) final class',
                       '@MainActor @Observable final class', '@MainActor\nfinal class'):
            with self.subTest(header=header):
                attributed = source.replace('@MainActor final class', header)
                self.assertFalse(self.findings(attributed, 'param-order'))
        # With every stored field recognized, preserve the responsibility groups.
        reordered = source.replace(
            '        resourceStore: ResourceStore,\n        onChooseItem: @escaping @MainActor (Item) -> Void,',
            '        onChooseItem: @escaping @MainActor (Item) -> Void,\n        resourceStore: ResourceStore,')
        self.assertTrue(self.findings(reordered, 'param-order'))

    def test_comments_strings_and_locals_do_not_create_findings(self):
        source = '// func work(long: Int = 0, a: Int) {}\nlet text = "func work(long: Int = 0, a: Int) {}"\nfunc work() { let longer = 0; let a = 1 }'
        for rule in ('property-order', 'param-order', 'no-default-params'):
            self.assertFalse(self.findings(source, rule))


class RawCLIFlows(unittest.TestCase):
    def run_script(self, root, *args, script='style_lint.py'):
        executable = Path(__file__).with_name(script).resolve()
        return subprocess.run([sys.executable, str(executable), *args],
                              cwd=root, capture_output=True, text=True)

    def test_json_contract_reports_raw_findings_and_all_owned_rules(self):
        expected_rules = {
            'stacked-closings', 'property-order', 'init-order', 'unlabeled',
            'param-order', 'no-default-params',
            'bool-param', 'subview-suffix', 'one-line-type-body',
            'layout-constants', 'split-condition', 'member-order',
        }
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'Example.swift').write_text(
                '// stylelint:disable:next unlabeled - Framework boundary\n'
                'func example(_ value: Int) {}\n')
            result = self.run_script(root, '--json', './Example.swift')
            self.assertEqual(0, result.returncode, result.stderr)
            payload = json.loads(result.stdout)
            self.assertEqual({'version', 'rules', 'findings'}, set(payload))
            self.assertEqual(1, payload['version'])
            self.assertEqual({rule: 'error'
                              for rule in expected_rules}, payload['rules'])
            self.assertEqual([{
                'path': './Example.swift', 'line': 2, 'rule': 'unlabeled',
                'message': 'Give owned API parameters external labels.',
            }], payload['findings'])
            text = self.run_script(root, './Example.swift')
            self.assertEqual(1, text.returncode)
            self.assertIn('./Example.swift:2: warning: unlabeled', text.stdout)
            (root / 'Example.swift').write_text('private struct Example {}\n')
            empty = self.run_script(root, '--json', 'Example.swift')
            self.assertEqual(0, empty.returncode)
            self.assertEqual([], json.loads(empty.stdout)['findings'])
            self.assertEqual(expected_rules, set(json.loads(empty.stdout)['rules']))
            self.assertEqual(0, self.run_script(root, 'Example.swift').returncode)

    def test_paths_are_required_for_both_scripts_and_io_errors_exit_two(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for script in ('style_lint.py', 'style_format.py'):
                with self.subTest(script=script):
                    self.assertEqual(2, self.run_script(root, script=script).returncode)
            for args in [('--json',), ('--json', 'missing.swift'),
                         ('--allowlist', 'ignored.json', 'missing.swift')]:
                result = self.run_script(root, *args)
                self.assertEqual(2, result.returncode)
                self.assertEqual('', result.stdout)
                self.assertTrue(result.stderr)
            (root / 'Bad.swift').write_bytes(b'\xff')
            result = self.run_script(root, '--json', 'Bad.swift')
            self.assertEqual(2, result.returncode)
            self.assertEqual('', result.stdout)

    def test_test_suffix_applies_only_to_directory_endings(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for folder in ('AppTests', 'TestsSupport', 'Specs', 'Sources'):
                (root / folder).mkdir()
                (root / folder / 'Example.swift').write_text('import UIKit\nlet a = 44\nlet b = 44\n')
            (root / 'Tests.swift').write_text('import UIKit\nlet a = 44\nlet b = 44\n')
            cases = [
                ('AppTests', (), False), ('TestsSupport', (), True),
                ('Tests.swift', (), True), ('Specs', ('--test-suffix', 'Specs'), False),
                ('AppTests', ('--test-suffix', 'Specs'), True),
            ]
            for path, options, expected in cases:
                with self.subTest(path=path, options=options):
                    result = self.run_script(root, '--json', *options, path)
                    self.assertEqual(0, result.returncode, result.stderr)
                    findings = json.loads(result.stdout)['findings']
                    self.assertEqual(expected, any(f['rule'] == 'layout-constants' for f in findings))
            # Test callers are excluded using the same suffix rule.
            (root / 'Sources' / 'Example.swift').write_text('func run(slow: Bool) {}\n')
            (root / 'Specs' / 'Example.swift').write_text('run(slow: true)\n')
            for options, expected in [((), True), (('--test-suffix', 'Specs'), False)]:
                result = self.run_script(root, '--json', *options, 'Sources', 'Specs')
                self.assertEqual(0, result.returncode, result.stderr)
                self.assertEqual(expected, any(f['rule'] == 'bool-param'
                                              for f in json.loads(result.stdout)['findings']))


if __name__ == '__main__':
    unittest.main()
