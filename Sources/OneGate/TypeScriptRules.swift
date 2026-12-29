import Foundation

/// oxlint's configuration of every repository. Each rule is named and an error, none on by a category, as a release of
/// oxlint moves rules between them: typescript-eslint's strictTypeChecked and ESLint's recommended sets, oxlint's
/// correctness rules, and those that leave one way to write a thing or make what is implicit explicit (a value that may
/// be null as a condition, a switch that misses a case, a function whose return type is left out). An `as` (but
/// `as const`), a `!`, an `any` and a `@ts-` comment each turn off the check that would stop the next mistake. A tool's
/// `*.config.ts` is read by its default export. A namespace is taken, as tsc refuses one that holds a value
/// (`erasableSyntaxOnly`). JavaScript has no types to write, so the rules that ask for one are off in it, and tsc does
/// not read it, so a name nothing defines is oxlint's to find: one another script defines is read as `globalThis.htmx`.
let oxlintConfiguration = """
  {
    "plugins": ["typescript", "import", "unicorn", "oxc", "promise", "node"],
    "categories": { "correctness": "off" },
    "rules": {
      "array-callback-return": "error",
      "constructor-super": "error",
      "curly": "error",
      "default-param-last": "error",
      "eqeqeq": "error",
      "for-direction": "error",
      "getter-return": "error",
      "import/default": "error",
      "import/export": "error",
      "import/named": "error",
      "import/namespace": "error",
      "import/no-absolute-path": "error",
      "import/no-commonjs": "error",
      "import/no-cycle": "error",
      "import/no-default-export": "error",
      "import/no-empty-named-blocks": "error",
      "import/no-mutable-exports": "error",
      "import/no-self-import": "error",
      "no-array-constructor": "error",
      "no-async-promise-executor": "error",
      "no-caller": "error",
      "no-case-declarations": "error",
      "no-class-assign": "error",
      "no-compare-neg-zero": "error",
      "no-cond-assign": "error",
      "no-const-assign": "error",
      "no-constant-binary-expression": "error",
      "no-constant-condition": "error",
      "no-constructor-return": "error",
      "no-control-regex": "error",
      "no-debugger": "error",
      "no-delete-var": "error",
      "no-dupe-class-members": "error",
      "no-dupe-else-if": "error",
      "no-dupe-keys": "error",
      "no-duplicate-case": "error",
      "no-duplicate-imports": "error",
      "no-else-return": "error",
      "no-empty": "error",
      "no-empty-character-class": "error",
      "no-empty-pattern": ["error", {"allowObjectPatternsAsParameters": true}],
      "no-empty-static-block": "error",
      "no-eq-null": "error",
      "no-eval": "error",
      "no-ex-assign": "error",
      "no-extend-native": "error",
      "no-extra-bind": "error",
      "no-extra-boolean-cast": "error",
      "no-fallthrough": "error",
      "no-func-assign": "error",
      "no-global-assign": "error",
      "no-implicit-coercion": "error",
      "no-implicit-globals": "error",
      "no-import-assign": "error",
      "no-invalid-regexp": "error",
      "no-irregular-whitespace": "error",
      "no-iterator": "error",
      "no-loop-func": "error",
      "no-loss-of-precision": "error",
      "no-misleading-character-class": "error",
      "no-multi-assign": "error",
      "no-nested-ternary": "error",
      "no-new": "error",
      "no-new-native-nonconstructor": "error",
      "no-new-wrappers": "error",
      "no-nonoctal-decimal-escape": "error",
      "no-obj-calls": "error",
      "no-param-reassign": "error",
      "no-promise-executor-return": "error",
      "no-proto": "error",
      "no-prototype-builtins": "error",
      "no-regex-spaces": "error",
      "no-restricted-imports": ["error", {"paths": [
        {"name": "assert", "message": "write import assert from \\"node:assert/strict\\""},
        {"name": "assert/strict", "message": "write import assert from \\"node:assert/strict\\""},
        {"name": "node:assert", "message": "write import assert from \\"node:assert/strict\\", whose equal compares with ==="},
        {"name": "node:assert/strict", "allowImportNames": ["default"], "message": "write import assert from \\"node:assert/strict\\""}
      ]}],
      "no-self-assign": "error",
      "no-self-compare": "error",
      "no-sequences": "error",
      "no-setter-return": "error",
      "no-shadow": "error",
      "no-shadow-restricted-names": "error",
      "no-sparse-arrays": "error",
      "no-this-before-super": "error",
      "no-unassigned-vars": "error",
      "no-unexpected-multiline": "error",
      "no-unmodified-loop-condition": "error",
      "no-unneeded-ternary": "error",
      "no-unreachable": "error",
      "no-unreachable-loop": "error",
      "no-unsafe-finally": "error",
      "no-unsafe-negation": "error",
      "no-unsafe-optional-chaining": "error",
      "no-unused-expressions": "error",
      "no-unused-labels": "error",
      "no-unused-private-class-members": "error",
      "no-unused-vars": "error",
      "no-useless-assignment": "error",
      "no-useless-backreference": "error",
      "no-useless-catch": "error",
      "no-useless-concat": "error",
      "no-useless-constructor": "error",
      "no-useless-escape": "error",
      "no-useless-rename": "error",
      "no-useless-return": "error",
      "no-var": "error",
      "no-with": "error",
      "object-shorthand": "error",
      "oxc/approx-constant": "error",
      "oxc/bad-array-method-on-arguments": "error",
      "oxc/bad-bitwise-operator": "error",
      "oxc/bad-char-at-comparison": "error",
      "oxc/bad-comparison-sequence": "error",
      "oxc/bad-match-all-arg": "error",
      "oxc/bad-min-max-func": "error",
      "oxc/bad-object-literal-comparison": "error",
      "oxc/bad-replace-all-arg": "error",
      "oxc/const-comparisons": "error",
      "oxc/double-comparisons": "error",
      "oxc/erasing-op": "error",
      "oxc/misrefactored-assign-op": "error",
      "oxc/missing-throw": "error",
      "oxc/number-arg-out-of-range": "error",
      "oxc/only-used-in-recursion": "error",
      "oxc/uninvoked-array-callback": "error",
      "prefer-const": "error",
      "prefer-rest-params": "error",
      "prefer-spread": "error",
      "preserve-caught-error": "error",
      "node/no-process-env": "error",
      "promise/no-callback-in-promise": "error",
      "promise/no-multiple-resolved": "error",
      "promise/no-new-statics": "error",
      "promise/no-return-in-finally": "error",
      "promise/valid-params": "error",
      "radix": "error",
      "require-yield": "error",
      "typescript/array-type": ["error", {"default": "array", "readonly": "array"}],
      "typescript/await-thenable": "error",
      "typescript/ban-ts-comment": ["error", {"minimumDescriptionLength": 10}],
      "typescript/consistent-generic-constructors": "error",
      "typescript/consistent-indexed-object-style": "error",
      "typescript/consistent-type-assertions": ["error", {"assertionStyle": "never"}],
      "typescript/consistent-type-definitions": "error",
      "typescript/consistent-type-imports": "error",
      "typescript/explicit-function-return-type": ["error", {"allowExpressions": true, "allowTypedFunctionExpressions": true}],
      "typescript/method-signature-style": "error",
      "typescript/no-array-delete": "error",
      "typescript/no-base-to-string": "error",
      "typescript/no-confusing-non-null-assertion": "error",
      "typescript/no-confusing-void-expression": "error",
      "typescript/no-deprecated": "error",
      "typescript/no-duplicate-enum-values": "error",
      "typescript/no-duplicate-type-constituents": "error",
      "typescript/no-dynamic-delete": "error",
      "typescript/no-empty-object-type": "error",
      "typescript/no-explicit-any": "error",
      "typescript/no-extra-non-null-assertion": "error",
      "typescript/no-extraneous-class": "error",
      "typescript/no-floating-promises": ["error", {"allowForKnownSafeCalls": [{"from": "package", "package": "node:test", "name": ["test", "it", "describe", "suite", "before", "after", "beforeEach", "afterEach"]}]}],
      "typescript/no-for-in-array": "error",
      "typescript/no-generated-empty-object-type": "error",
      "typescript/no-implied-eval": "error",
      "typescript/no-import-type-side-effects": "error",
      "typescript/no-inferrable-types": "error",
      "typescript/no-invalid-void-type": "error",
      "typescript/no-meaningless-void-operator": "error",
      "typescript/no-misused-new": "error",
      "typescript/no-misused-promises": "error",
      "typescript/no-misused-spread": "error",
      "typescript/no-mixed-enums": "error",
      "typescript/no-non-null-asserted-nullish-coalescing": "error",
      "typescript/no-non-null-asserted-optional-chain": "error",
      "typescript/no-non-null-assertion": "error",
      "typescript/no-redundant-type-constituents": "error",
      "typescript/no-require-imports": "error",
      "typescript/no-this-alias": "error",
      "typescript/no-unnecessary-boolean-literal-compare": "error",
      "typescript/no-unnecessary-condition": "error",
      "typescript/no-unnecessary-parameter-property-assignment": "error",
      "typescript/no-unnecessary-template-expression": "error",
      "typescript/no-unnecessary-type-arguments": "error",
      "typescript/no-unnecessary-type-assertion": "error",
      "typescript/no-unnecessary-type-constraint": "error",
      "typescript/no-unnecessary-type-conversion": "error",
      "typescript/no-unnecessary-type-parameters": "error",
      "typescript/no-unsafe-argument": "error",
      "typescript/no-unsafe-assignment": "error",
      "typescript/no-unsafe-call": "error",
      "typescript/no-unsafe-class-instance-assignment": "error",
      "typescript/no-unsafe-declaration-merging": "error",
      "typescript/no-unsafe-enum-assignment": "error",
      "typescript/no-unsafe-enum-comparison": "error",
      "typescript/no-unsafe-function-type": "error",
      "typescript/no-unsafe-member-access": "error",
      "typescript/no-unsafe-return": "error",
      "typescript/no-unsafe-unary-minus": "error",
      "typescript/no-useless-default-assignment": "error",
      "typescript/no-useless-empty-export": "error",
      "typescript/no-wrapper-object-types": "error",
      "typescript/only-throw-error": "error",
      "typescript/prefer-as-const": "error",
      "typescript/prefer-literal-enum-member": "error",
      "typescript/prefer-namespace-keyword": "error",
      "typescript/prefer-nullish-coalescing": "error",
      "typescript/prefer-optional-chain": "error",
      "typescript/prefer-promise-reject-errors": "error",
      "typescript/prefer-reduce-type-parameter": "error",
      "typescript/prefer-return-this-type": "error",
      "typescript/promise-function-async": "error",
      "typescript/related-getter-setter-pairs": "error",
      "typescript/require-array-sort-compare": "error",
      "typescript/require-await": "error",
      "typescript/restrict-plus-operands": ["error", {"allowAny": false, "allowBoolean": false, "allowNullish": false, "allowNumberAndString": false, "allowRegExp": false}],
      "typescript/restrict-template-expressions": ["error", {"allowAny": false, "allowBoolean": false, "allowNever": false, "allowNullish": false, "allowNumber": false, "allowRegExp": false}],
      "typescript/return-await": ["error", "error-handling-correctness-only"],
      "typescript/strict-boolean-expressions": "error",
      "typescript/strict-void-return": "error",
      "typescript/switch-exhaustiveness-check": "error",
      "typescript/triple-slash-reference": "error",
      "typescript/unbound-method": "error",
      "typescript/unified-signatures": "error",
      "typescript/use-unknown-in-catch-callback-variable": "error",
      "unicorn/no-accessor-recursion": "error",
      "unicorn/no-array-fill-with-reference-type": "error",
      "unicorn/no-array-reverse": "error",
      "unicorn/no-array-sort": "error",
      "unicorn/no-await-in-promise-methods": "error",
      "unicorn/no-confusing-array-with": "error",
      "unicorn/no-empty-file": "error",
      "unicorn/no-immediate-mutation": "error",
      "unicorn/no-instanceof-builtins": "error",
      "unicorn/no-invalid-fetch-options": "error",
      "unicorn/no-invalid-remove-event-listener": "error",
      "unicorn/no-length-as-slice-end": "error",
      "unicorn/no-negation-in-equality-check": "error",
      "unicorn/no-new-array": "error",
      "unicorn/no-object-as-default-parameter": "error",
      "unicorn/no-single-promise-in-promise-methods": "error",
      "unicorn/no-thenable": "error",
      "unicorn/no-unnecessary-await": "error",
      "unicorn/no-useless-error-capture-stack-trace": "error",
      "unicorn/no-useless-fallback-in-spread": "error",
      "unicorn/no-useless-length-check": "error",
      "unicorn/no-useless-spread": "error",
      "unicorn/prefer-node-protocol": "error",
      "unicorn/prefer-set-size": "error",
      "unicorn/prefer-string-starts-ends-with": "error",
      "unicorn/require-module-specifiers": "error",
      "use-isnan": "error",
      "valid-typeof": "error"
    },
    "overrides": [
      {
        "files": ["**/*.config.{ts,mts,js,mjs}"],
        "rules": { "import/no-default-export": "off", "node/no-process-env": "off" }
      },
      {
        "files": ["**/environment.{ts,mts,js,mjs}"],
        "rules": { "node/no-process-env": "off" }
      },
      {
        "files": ["\(filesOfJavaScript)"],
        "env": { "browser": true, "node": true, "es2024": true },
        "rules": {
          "no-undef": "error",
          "typescript/explicit-function-return-type": "off",
          "typescript/no-unsafe-argument": "off",
          "typescript/no-unsafe-assignment": "off",
          "typescript/no-unsafe-call": "off",
          "typescript/no-unsafe-member-access": "off",
          "typescript/no-unsafe-return": "off",
          "typescript/restrict-plus-operands": "off",
          "typescript/restrict-template-expressions": "off",
          "typescript/strict-boolean-expressions": "off"
        }
      }
    ]
  }
  """

/// The rules of `oxlintConfiguration` that no component is held to, each with why: they judge the code svelte2tsx makes of
/// right markup by what stands around it, which no place in it tells apart.
let oxlintRulesOffInComponents = [
  "no-loop-func": "an {#each} is a loop, and a handler in it writes the state of the script",
  "no-unused-expressions": "each expression of the markup is a statement",
  "prefer-const": "each name that an {#each} or a $props() gives is a let",
]

/// `oxlintConfiguration` as it holds for the TypeScript made of components. One whose scripts are JavaScript is freed of
/// what the configuration takes from a file of JavaScript, but for its no-undef, as tsc finds an unknown name there.
func oxlintConfigurationOfComponents(areJavaScript: Bool) throws -> String {
  let read = try JSONSerialization.jsonObject(with: Data(oxlintConfiguration.utf8))
  guard var configuration = read as? [String: Any],
    var rules = configuration["rules"] as? [String: Any],
    let overrides = configuration["overrides"] as? [[String: Any]],
    let ofJavaScript = overrides.first(where: { $0["files"] as? [String] == [filesOfJavaScript] }),
    let changed = ofJavaScript["rules"] as? [String: String]
  else { throw Refused("OneGate's configuration of oxlint does not hold its rules of JavaScript") }
  let off =
    oxlintRulesOffInComponents.keys
    + (areJavaScript ? changed.filter { $0.value == "off" }.map { $0.key } : [])
  for rule in off {
    guard rules.updateValue("off", forKey: rule) != nil else {
      throw Refused("OneGate's configuration of oxlint has no rule \(rule) to take from components")
    }
  }
  configuration["rules"] = rules
  return String(
    decoding: try JSONSerialization.data(withJSONObject: configuration), as: UTF8.self)
}

private let filesOfJavaScript = "**/*.{js,jsx,mjs,cjs}"

/// What mends a finding whose rule's own words name no fix, by the rule's name.
let oxlintFixes = [
  "consistent-type-assertions":
    "parse the value at the boundary into a type, narrow it (typeof, in, a type predicate), or check a literal with "
    + "satisfies",
  "no-default-export": "export it by its name; only a tool's *.config.ts has a default export",
  "no-explicit-any": "write its type, or unknown and narrow it",
  "no-floating-promises": "await it",
  "no-misused-promises": "pass a function that returns nothing, and handle the promise inside it",
  "no-non-null-assertion": "handle the case where it is null or undefined",
  "no-process-env":
    "read it in a file named environment.ts, which exports each value by its name; a tool's *.config.ts may read it too",
  "no-unnecessary-condition":
    "delete the condition; where it reads a let of $state(false) that something changes later, write the type, "
    + "$state<boolean>(false)",
  "no-undef":
    "spell it as it is defined or import it; one another script defines is read as globalThis.name",
  "promise-function-async": "write async before the function",
  "require-array-sort-compare":
    "give the order: of numbers (a, b) => a - b; of strings as they are sorted now, by code unit, "
    + "(a, b) => Number(a > b) - Number(a < b); of text shown to a person a.localeCompare(b), another order",
  "restrict-template-expressions":
    "write the text it is to have: String(n) of a number, a field of an object, the case where it is null",
  "strict-boolean-expressions":
    "compare it with what is meant: === undefined, === null, === \"\", === 0",
  "strict-void-return": "put the call in braces, so the function returns nothing",
  "switch-exhaustiveness-check": "write a case for each one named",
]

/// The fix of each rule of `astGrepRules`, by its name, the id it is given less its language.
let astGrepFixes = [
  "assert-with-a-message":
    "assert.equal(got, want) of one value; of a condition that narrows a type or has no equal, a second argument "
    + "that holds what was got: assert.ok(condition, `got ${got}`)",
  "catch-is-awaited": "await before it, or void before it where nothing is to wait",
]

/// The rules oxlint has none for, as ast-grep reads them, in each language it names a TypeScript or JavaScript file.
let astGrepRules = ["TypeScript", "Tsx", "JavaScript"].map { language in
  """
  id: assert-with-a-message-\(language.lowercased())
  language: \(language)
  severity: error
  message: an assertion of a condition fails without saying a value
  rule:
    any:
      - pattern: assert.ok($CONDITION)
      - pattern: assert($CONDITION)
  ---
  id: catch-is-awaited-\(language.lowercased())
  language: \(language)
  severity: error
  message: what follows does not wait for the promise, which oxlint takes as handled by its catch
  rule:
    kind: expression_statement
    has:
      pattern: $PROMISE.catch($$$HANDLER)
  """
}.joined(separator: "\n---\n")

/// Biome's configuration of every repository: the layout of TypeScript, JavaScript and CSS, imports sorted. The rules
/// are oxlint's and Stylelint's.
let biomeConfiguration = """
  {
    "root": true,
    "formatter": { "indentStyle": "space", "indentWidth": 2, "lineWidth": 120 },
    "css": { "parser": { "tailwindDirectives": true } },
    "linter": { "enabled": false }
  }
  """

/// Stylelint's configuration of every repository: every rule that finds what a browser drops with no word (a value its
/// property does not take, a custom property or an animation no file defines), and Tailwind's at-rules, named so that a
/// misspelt one is found. Three rules of its recommended set are left out: two read a Tailwind `@utility`'s body as
/// standing outside any rule, and `no-descending-specificity` reports selectors that never match one element.
let stylelintConfiguration = """
  {
    "languageOptions": {
      "syntax": {
        "atRules": {
          "apply": {"prelude": "<any-value>"},
          "config": {"prelude": "<any-value>"},
          "custom-variant": {"prelude": "<any-value>"},
          "plugin": {"prelude": "<any-value>"},
          "reference": {"prelude": "<any-value>"},
          "source": {"prelude": "<any-value>"},
          "theme": {"prelude": "[default | inline | static | reference]*"},
          "utility": {"prelude": "<any-value>"},
          "variant": {"prelude": "<any-value>"}
        }
      }
    },
    "rules": {
      "annotation-no-unknown": true,
      "at-charset-rule-no-invalid": true,
      "at-rule-descriptor-no-unknown": true,
      "at-rule-descriptor-value-no-unknown": true,
      "at-rule-no-deprecated": true,
      "at-rule-no-unknown": true,
      "at-rule-prelude-no-invalid": true,
      "block-no-empty": true,
      "comment-no-empty": true,
      "custom-property-no-missing-var-function": true,
      "declaration-block-no-duplicate-custom-properties": true,
      "declaration-block-no-duplicate-properties": [true, {"ignore": ["consecutive-duplicates-with-different-syntaxes"]}],
      "declaration-block-no-shorthand-property-overrides": true,
      "declaration-property-value-keyword-no-deprecated": true,
      "declaration-property-value-no-unknown": true,
      "font-family-no-duplicate-names": true,
      "font-family-no-missing-generic-family-keyword": true,
      "function-calc-no-unspaced-operator": true,
      "keyframe-block-no-duplicate-selectors": true,
      "keyframe-declaration-no-important": true,
      "media-feature-name-no-unknown": true,
      "media-feature-name-value-no-unknown": true,
      "media-query-no-invalid": true,
      "media-type-no-deprecated": true,
      "named-grid-areas-no-invalid": true,
      "no-duplicate-at-import-rules": true,
      "no-duplicate-selectors": true,
      "no-empty-source": true,
      "no-invalid-double-slash-comments": true,
      "no-invalid-position-at-import-rule": true,
      "no-irregular-whitespace": true,
      "no-unknown-animations": true,
      "no-unknown-custom-media": true,
      "no-unknown-custom-properties": true,
      "property-no-deprecated": true,
      "property-no-unknown": true,
      "selector-anb-no-unmatchable": true,
      "selector-no-deprecated": true,
      "selector-no-invalid": true,
      "selector-no-unmatchable": true,
      "selector-pseudo-class-no-unknown": true,
      "selector-pseudo-element-no-unknown": true,
      "selector-type-no-unknown": [true, {"ignore": ["custom-elements"]}],
      "string-no-newline": [true, {"ignore": ["at-rule-preludes", "declaration-values"]}],
      "syntax-string-no-invalid": true,
      "value-no-invalid": true
    }
  }
  """

/// The compiler options every tsconfig.json writes, in this order: every check the compiler has that no program needs
/// to be without, and only syntax node runs by stripping the types. Written in the file and not given by the gate, so
/// tsc run by hand reports what the gate does.
package let standardCompilerOptions: KeyValuePairs = [
  "strict": true, "noUncheckedIndexedAccess": true, "exactOptionalPropertyTypes": true,
  "noImplicitOverride": true, "noImplicitReturns": true, "noFallthroughCasesInSwitch": true,
  "noPropertyAccessFromIndexSignature": true, "noUnusedLocals": true, "noUnusedParameters": true,
  "noUncheckedSideEffectImports": true, "allowUnreachableCode": false, "allowUnusedLabels": false,
  "erasableSyntaxOnly": true, "verbatimModuleSyntax": true, "allowImportingTsExtensions": true,
  "noEmit": true,
]

/// Those a tsconfig.json does not write otherwise than here: each takes a part of `strict`, or all checking, away.
let optionsThatLoosen = [
  "alwaysStrict": true, "noImplicitAny": true, "noImplicitThis": true, "strictNullChecks": true,
  "strictFunctionTypes": true, "strictBindCallApply": true, "strictPropertyInitialization": true,
  "strictBuiltinIteratorReturn": true, "useUnknownInCatchVariables": true, "noCheck": false,
]
