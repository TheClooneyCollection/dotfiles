# Structure and dependencies

Separate responsibilities and make dependencies, concurrency and domain boundaries explicit.

6. **View model or view state, by one test.** If it changes something, awaits or holds a dependency, it's a view model. If the same input always gives the same output, it's a view state: data plus pure methods. The view model builds the view states; the view only renders them. Swift: `@Observable @MainActor final class TodoListViewModel` builds `nonisolated struct TodoRowState: Equatable`.
7. **Inject capabilities, not logic.** A capability is one function type (`fetchForecast`, `saveItems`); a `Dependencies` record groups them and makes no choices; a consumer takes only the functions it uses, with each view model declaring its own operation values, which may group by dependency boundary (remote API, ledger/store) as in the dependency lists below. Functions that act on the same thing (fetch and submit orders, load and save a token) go in one plain operation value named for it; a consumer that uses only one of them takes that function alone. Name the value by its full responsibility, keep its capabilities injected, and ask before adding an abstraction when the boundary is unclear. An interface only when several operations are always swapped together and a second real implementation exists. Conversion, rounding, formatting and sanitising are plain functions, never injected: there is nothing to swap. Swift: `typealias FetchForecast = @Sendable (City) async throws -> Forecast`; `OrderOperations` holds injected `fetch` and `submit` functions, passed as `orderOperations`; a `static func` for the pure part.

    **Consumer-owned dependencies.** An ID maker may stay with the store whose records it keys, instead of the separate clock and IDs group. Adapt application-wide values at construction, so adding a capability to the app does not widen every screen's dependencies. Swift: `SummaryViewModel.Remote` holds `addMoney`, `fetchAccounts` and `fetchTransactions`; `SummaryViewModel.Ledger` holds `load`, `save` and `makeTransferID`. Their labeled adapter initializers copy those functions from the app-wide values:

    ```swift
    nonisolated extension SummaryViewModel.Remote {
        init(remote: Dependencies.Remote) {
            self.init(
                addMoney: remote.addMoney,
                fetchAccounts: remote.fetchAccounts,
                fetchTransactions: remote.fetchTransactions,
            )
        }
    }

    nonisolated extension SummaryViewModel.Ledger {
        init(ledger: Dependencies.Ledger) {
            self.init(load: ledger.load, save: ledger.save, makeTransferID: ledger.makeTransferID)
        }
    }
    ```

8. **Configuration is what deploys change; paths are code.** Base URL, API version and keys live in a configuration value passed inward; endpoint paths and query names are private constants in the endpoint builder. Tests pass `https://example.com` to prove nothing is hard-coded. Swift: `struct APIConfiguration { let baseURL: URL }`; `private enum Path { static let forecast = "v1/forecast" }`.
9. **Say the concurrency contract out loud.** A type that crosses a thread, task or callback boundary declares that it is safe to, even where the compiler would infer it, so an unsafe field fails at the definition rather than at a distant use. Keep the toolchain's defaults until profiling asks for more. Swift: with main-actor default isolation, write `nonisolated` and `: Sendable` on every such type and on its extensions too (nested types and extensions don't inherit it); no `@concurrent` until profiling asks.
10. **Each layer owns its failures, typed.** The client normalises transport, status and decode failures into its own error while retaining necessary diagnostics through boundary logging or necessary error metadata; the repository decides policy (drop a malformed item, fall back to cached data); the view model maps actionable failures to state. Treat intentional cancellation as lifecycle control, not a request failure the user must handle. Swift: a nested `enum Error: Swift.Error` and functions `throws(Error)`; keep cases payload-free unless needed, including for diagnostics, and preserve `Equatable` where useful for `#expect(throws:)`. Choose the diagnostic and cancellation mechanisms at the boundary; neither arbitrary underlying errors reaching the UI, a universal `.cancelled` case, nor a particular logging implementation is required.
11. **Validate where the value is made, then trust it.** A domain initialiser checks ranges (an age of 13 to 120 on a sign-up form); decoding routes through that initialiser, since a synthesised decoder skips it; mappers reject instead of coerce. No re-checks downstream. A separate wire type is optional when the wire shape matches the model one to one and decoding still runs the validating initialiser. Swift: a custom `init(from decoder:)` that calls the throwing `init`; a whole-match regex before `Decimal(string:)`, which reads `"12abc"` as 12.
12. **Precision-bearing values use a decimal type, parsed from strings.** Money is the common case. A price, a dose, a measured weight: anything a user types or a server sends as a string to protect precision. Wire types carry the string; user text is parsed with its locale; the domain holds a decimal, never a binary float; rounding is one explicit domain operation with a named mode. Swift: `Decimal`, `Decimal(string:)`, one `rounded(decimals:mode:)` helper.
13. **Boundary conversion earns its types.** Keep wire-format logic in the network or serialization layer; domain types need not adopt API encoding concerns. Avoid a second enum that mechanically mirrors domain cases solely to serialize them: custom encoding alone is not an independent responsibility. For one bespoke request format, encode in the request DTO. When deliberately choosing a shared multi-type field representation, use a format-shaped value rather than business-shaped cases; this choice needs neither hypothetical reuse nor a universal JSON abstraction. Implement only supported cases needed now, without speculative protocols or type erasure. Swift: either a request DTO's `encode(to:)`, or an `Encodable` wire value with `string`, `array`, `number` and `null` cases. A private domain extension in the network-layer file can convert to that value; the DTO stores it and uses synthesized encoding. Use wire DTO enums when they have an independent responsibility; the format-shaped value is optional.
14. **Make meaning visible at the boundary.** Types, fields, functions and boundaries should reveal what a value means, who owns it and why values travel together, without positional guesswork or reading implementation. Use named values for cohesive multi-value boundary payloads; keep distinct domain operations distinct and domain payloads separate from wire DTOs. An injected function type with more than one input takes one named request struct, since closure types cannot carry argument labels; a single input stays positional. Elsewhere, lightweight local cases can use labelled tuples or typealiases; wrap values for meaning, not merely to reduce argument count. Swift: `Submit = @Sendable (AnswerSubmission) async throws -> SessionStep`, with immutable named `answer`, `sessionID` and `questionID` fields, instead of three positional arguments; a separate request DTO owns the wire representation.

    ```swift
    // Not: typealias FetchOrders = @Sendable (AccessToken, Account, DateInterval) async throws(APIError) -> [Order]
    typealias FetchOrders = @Sendable (FetchOrdersRequest) async throws(APIError) -> [Order]

    nonisolated struct FetchOrdersRequest: Sendable {
        let token: AccessToken
        let period: DateInterval
        let account: Account
    }
    ```

    **Explicit argument labels.** Always give functions and initializers explicit external argument labels, including the first parameter; never use `_` to omit one in an API you own. Choose the function name and labels together so the call reveals the operation and each argument's role; a vague `id` or `value` is not enough when it hides the domain meaning. Swift: `func begin(resuming: Bool, sessionID: SessionID) async`, called as `begin(resuming: true, sessionID: id)`. Preserve and document signatures required by external protocols or overrides; label your own helpers explicitly. Swift closure function types and calls through function values cannot carry external argument labels; an ignored closure input or pattern `_` is not an omitted declaration label. Use the named boundary payload above when positional inputs hide their meaning.

    **One use case, one signature.** When callers have distinct shapes, give each shape a function or overload instead of an optional parameter, a Boolean flag or a default. Put shared work in the narrower function; the wider function delegates and adds its extra step. A literal `nil`, `true` or `false` at a call site signals that the caller already knows its case and should call it directly. Keep optionals that represent real data known only at runtime, such as a server-provided field. Delete unused parameters; a default is an implicit overload for the omitted case, which is why app code has none. This is a review rule, not linted.

    Examples: split `makeNavigation(root: Screen?)` called with `nil` into `makeNavigation()` and `makeNavigation(root: Screen)`; replace `load(showSpinner: Bool)` with `load()` and `loadShowingSpinner()`; make `Message(title:action:)`’s action non-optional when every message supplies one.

15. **Group by responsibility.** Group properties and methods by their shared job, not by mutability, access level or type. Keep declarations within each property group adjacent with one blank line between groups, and related methods adjacent. Names explain groups; add no section comments when the stages or groups are already clear. Inside functions and computed properties, use one blank line between meaningful stages: early exits, preparation, work or effects, and the final return. Separate a final return from preceding work; a trivial single-stage accessor needs no artificial sections. Keep one operation's statements, related branches and cohesive UI composition together; review semantic step paragraphs (including super calls and declaration/configuration boundaries) and format multi-condition branches and multiline statement and control-flow block gaps as in [layout.md](layout.md). In tests, separate setup, action and assertions; a multi-step flow groups each action with its observations rather than separating all actions from all assertions.

    **Files follow concepts.** Within each architectural boundary, group files by the concept they serve, keeping its models, identifiers and operations together. Swift: `Domain/` contains `Orders/`, `Products/`, `Customers/` and `Values/` for shared value types. `Networking/` mirrors that split for DTOs (`OrderDTO` etc.), with client files at its root.

    **Configure views at declaration.** Keep each view's fixed configuration beside its construction; lifecycle setup assembles the hierarchy, constraints and bindings before loading data. UIKit: configure each view in its property closure, rather than scattered `configureX` helpers. Keep wiring that needs the controller in `setUpViews()` and state-driven changes in rendering. After `super.viewDidLoad()`, call `setUpViews()`, `setUpConstraints()`, `bindViewModel()`, then the initial load action.

    **Swift name order.** Order stored properties within each responsibility group and function parameters (static, instance and free; initializers follow the property order below) by internal name length, short to long, then alphabetically (case-sensitive). Match internal names to external labels where possible; `in records:` measures `records`. Order property groups by their first name so the type trends short to long; keep each responsibility together. Properties not set by init come after injected properties, sorted among themselves. Init parameters and assignments follow stored-property order, including responsibility groups. When a grouped init conflicts with the lint’s name-length check, use a local `param-order` suppression with a reason. The lint preserves groups only when it recognizes every checked parameter as a stored property; otherwise it falls back to name order. See the [tooling limitations](../tooling/README.md#our-style-scripts). Call sites follow parameter order. App-source parameters have no defaults. Test code may use defaults, including fixture and test-double closures that call `fatalError("... not implemented")` when unexpectedly used. Keep parameters and call-site arguments adjacent, with one blank line between property and assignment groups.

    Exceptions: keep paired concepts together in natural order (`start/end`, `lhs/rhs`, `min/max`, `from/to`); rank a pair by its first name. A single trailing closure stays last. Preserve framework-fixed signatures (overrides, protocol requirements, `==`, `init(from:)`, Codable). These ordering exceptions do not permit default parameter values in app sources. Enum cases are not sorted. Init assignments follow property order. Use one object per configuration paragraph. Within consecutive statements for that object, order independent single-line assignments by their left-hand key path and calls by their receiver key path: short to long, then alphabetically. Multi-line statements form separate paragraphs under the layout rule. Statement ordering is lint-only; fix findings by hand after checking dependencies and setter effects. Where order matters, use `// stylelint:disable:next statement-order - <reason>`. In constraint closures, measure the constraint chain (`top`, `bottom`, `leading.trailing`), not the full line.

    Place the directive immediately above `init`: `// stylelint:disable:next param-order - Keep dependency and callback groups aligned with stored properties.` It suppresses only `param-order`; review any separate `property-order` finding.

    **Dependency lists.** Typealiases, stored properties, initializer parameters and live wiring use the same responsibility groups and item order. Order groups and items by the corresponding internal dependency/property names, not declaration lines or typealias spellings. Typealiases and properties have one blank line between groups; parameters and call-site arguments show groups by order alone.

    ```swift
    let now: Now
    let makeID: MakeID

    let tokenStorage: TokenStorage

    let orderOperations: OrderOperations

    init(
        now: @escaping Now,
        makeID: @escaping MakeID,
        tokenStorage: TokenStorage,
        orderOperations: OrderOperations,
    )
    ```

16. **Name projections; keep decisions explicit.** When case matching only extracts a value, put a named computed property on the enum and use it at the call site. Swift: `state.loadedItems` uses a `switch` inside the projection, returning the associated items for the matching case and `nil` otherwise. Keep `guard case` for validating an allowed action, unwrapping values needed together or exiting early; keep exhaustive `switch` for choosing behaviour. Optional projections and Boolean flags do not replace behavioural pattern matching.
