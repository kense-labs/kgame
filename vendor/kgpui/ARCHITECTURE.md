# kgpui architecture

The package has one public namespace, `kgpui`. Its [entry point](kgpui.k) composes application and presentation modules. Platform adapters are opt-in through `kgpui.desktop`, `kgpui.windows`, `kgpui.background`, `kgpui.browser` and `kgpui.macos`. Consumers can use the core without a graphics device or a window server.

## Repository boundary

[KUI](https://github.com/kense-labs/KUI) owns its component registry, application examples and migration tests. It consumes kgpui by Git revision. Keep consumer-specific integration tests in that repository. A kgpui checkout must build and test without a sibling KUI checkout. Library modules may import local modules and the approved K toolchain packages only.

## Dependency direction

```mermaid
flowchart TD
  macWindows[AppKit window entry] --> windows[Native window processes]
  macWindows --> macos
  macWindows --> ime
  ime[macOS input adapter] --> desktop
  windows --> desktop
  desktop[Desktop] --> app[Application]
  desktop --> view[Presentation]
  browser[Browser protocol] --> view
  browser --> app
  workers[Worker queues] --> app
  macos[AppKit accessibility, menus and pasteboard] --> app
  app --> domain[Domain]
  view --> domain
```

The [layout domain](domain/layout/identity.k) defines typed key encoding and equality. A digest selects candidates, then the parent handle and complete key bytes determine identity. [Presentation](presentation/identity.k) adapts entity generations, reserves handles and publishes only attached keys with the committed element records. The [bounded model](verification/ElementIdentity.tla) checks reorder, duplicate siblings, failed builds, reserved numbers and exhaustion. Hosts consume numeric handles without owning the key registry.

The [state domain](domain/state/keyed.k) tracks typed entities by resolved ID. It appends provisional keys, marks requested entries and compacts the list in place on commit. Rollback keeps the previous prefix. The [bounded model](verification/KeyedState.tla) checks initialization, handle uniqueness and lifetime against set membership. [Presentation](presentation/keyed.k) resolves parent-scoped paths and retains state-only keys without creating layout or accessibility nodes. The renderer returns its commit result to each enclosing state frame. View invalidation uses existing store observers.

[Frame scheduling](application/frame_callbacks.k) belongs to the application. A fixed dispatch boundary separates current callbacks from future work. Cancelled entries keep their positions until delivery ends, so a callback may cancel another, close a window or grow the queue. The [bounded model](verification/FrameCallbacks.tla) compares delivery against an immutable initial selection adjusted for cancellations and closure. Desktop adapters supply the clock and apply focus effects after layout. The application layer never imports a graphics backend.

[Conditional builders](presentation/composition.k) belong to presentation. A group holds a parent index and the first index allocated within its callback. The [scope model](verification/ChildGroups.tla) compares that representation to explicit sets of allowed parents. Mounting still delegates ID validation and the preservation of focus and capture to the layout domain.

The [state domain](domain/state/view_events.k) indexes typed subscriptions by sender and stores immutable delivery tokens. The [application](application/view_events.k) checks window ownership and attachment revisions before invoking user code and again before committing the result. Only the application can request a frame. The [view event model](verification/ViewEvents.tla) covers removal during delivery, conflicting writes and coalesced repaint requests.

The [browser adapter](infrastructure/browser_accessibility.k) owns DOM serialization, event decoding and the lifetime of each publication. The [application layer](application/accessible_actions.k) dispatches requests and applies staged edits. The [domain](domain/accessibility/semantics.k) defines node identity, relationships, roles and numeric bounds. Both browser and AppKit adapters share these rules. The [publication model](verification/BrowserPublication.tla) checks isolation, ordering and freshness across reused node IDs.

The arrows indicate source dependencies. The adapters accept and return types owned by the inner layers. For example, [desktop input](infrastructure/desktop.k) translates device events to [WindowInput](application/input.k). A test can submit the same events directly. The presentation layer emits a [Scene](presentation/scene.k) of draw commands, so rendering does not require platform handles in the layout tree.

## Image playback

Image format detection and decoding live in the graphics domain. The [JPEG parser](domain/graphics/jpeg.k) validates markers and allocates bounded coefficient storage. The [scan decoder](domain/graphics/jpeg_scan.k) owns prediction, restart and refinement state. The [refinement model](verification/JpegRefinement.tla) compares signed updates and zero runs with the ranks of zeros in a four-coefficient band. [Pixel reconstruction](domain/graphics/jpeg_pixels.k) performs the inverse transform, upsampling and color conversion before publishing RGBA. Presentation and GPU adapters consume the same `RenderImage` for every format.

The graphics domain reads [orientation metadata](domain/graphics/orientation.k) from JPEG APP1 and PNG eXIf. Static images use a single destination-to-source mapping before publication. The [orientation model](verification/Orientation.tla) checks the inverse against each forward transform, including dimension swaps.

The [PNG decoder](domain/graphics/png.k) checks the chunk stream before [animation decoding](domain/graphics/apng.k) reads frame controls. The [TIFF reader](domain/graphics/tiff.k) bounds the first directory and each strip or tile before expanding samples. The [tile model](verification/TiffTiles.tla) checks clipping, disjoint writes and plane order. The [LZW decoder](domain/graphics/lzw.k) shares dictionary expansion between GIF and TIFF while keeping bit order and width changes explicit. Embedded JPEG frames must match the enclosing block dimensions before coefficient allocation.

The [icon directory](domain/graphics/ico.k) selects one resource before decompression. Its [score proof](verification/IconChoice.smt2) checks ties and dimension limits. BMP files and icon bitmap entries share the [DIB decoder](domain/graphics/bitmap.k). It validates offsets relative to the selected payload and applies the icon mask after color expansion. The [row model](verification/BitmapRows.tla) checks alignment, direction and packed palette addressing.

The [WebP container](domain/graphics/webp.k) bounds each RIFF payload before dispatching to the [VP8 decoder](domain/graphics/vp8.k) or [lossless decoder](domain/graphics/vp8l.k). Key frames use the probability tables in [RFC 6386](https://www.rfc-editor.org/rfc/rfc6386). Color and compressed alpha share the [RFC 9649](https://www.rfc-editor.org/rfc/rfc9649) lossless stream reader. The [copy model](verification/WebpCopy.tla) checks overlapping pixel runs. The [palette model](verification/WebpPalette.tla) checks in-place expansion across padded rows.

The [GIF decoder](domain/graphics/gif.k) expands bounded LZW prefix chains and reconstructs a palette patch in display order. The [dictionary model](verification/GifDictionary.tla) compares prefix links and special code expansion to full strings in a small dictionary.

WebP, GIF and APNG share [frame composition](domain/graphics/animation.k) and publish a replacement only after the complete animation passes validation. The graphics domain owns the original pixels and microsecond frame boundaries. Each display canvas starts as a copy of the previous disposed state. The decoder updates only the affected patch for the next frame. The [disposal model](verification/ImageDisposal.tla) compares this with saving and restoring the previous canvas.

The [image cache](application/image_cache.k) owns request identity, decoded storage and subscriptions. Each ticket pairs a reusable slot with a serial that survives a cache clear. An exact comparison resolves hash collisions. Removing an entry compacts storage and updates offsets without changing other tickets. The [worker adapter](infrastructure/image_loader.k) owns threads, file access and bounded channels. Only the UI thread commits replies and requests redraws. The [bounded model](verification/ImageCache.tla) explores three request generations, late completions and window replacement. The domain provides image metadata and sampling. Presentation borrows frame and pixel slices and has no dependency on the cache or worker lifecycle.

The [application player](application/image_player.k) uses the window timer queue. Seeking by elapsed time avoids accumulating scheduling delays. The [timeline model](verification/ImagePlayback.tla) checks direct seeking against sequential advancement for four delays and finite or infinite plays. The [K tests](tests/render_image.k) cover all 216 three-patch sequences and 100 clock states in these examples. [Presentation](presentation/image.k) clamps stale frame indices after replacement, selects the fitted source tile before clipping and sends standard RGBA commands to both adapters.

## Styled rectangles

The [quad domain](domain/graphics/quad.k) snaps each edge once with half ties toward zero, computes elliptical inner corners and tracks dash phase around the perimeter. [Background sampling](domain/graphics/quad_fill.k) uses coordinates relative to the original rectangle. Ordered dithering uses absolute device coordinates. A crop changes the sampled interval without restarting the pattern. The [clip model](verification/QuadClip.tla) checks snapping, coverage and phase for either draw order across 945 one-dimensional splits. The [K tests](tests/quad.k) compare the same cases byte by byte.

[Presentation](presentation/quad.k) includes the crop offset and gradient dither phase in its image revision. The [shared cache](presentation/raster_cache.k) reserves disjoint ranges for quad, image and shadow revisions within the browser safe integer range. Desktop and browser adapters consume ordinary image commands. Opaque plain rectangles bypass rasterization.

## Box shadows

The [graphics domain](domain/graphics/box_shadow.k) covers logical bounds in device pixels, resolves spread and clips the output before allocating pixels. The blur follows [Raph Levien’s rounded rectangle approximation](https://raphlinus.github.io/graphics/2020/04/21/blurred-rounded-rects.html). Inset alpha multiplies the element silhouette by the complement of the hole coverage. [Presentation](presentation/box_shadow.k) validates a complete pass and then issues ordinary RGBA images in layer order. Pixel cache recycling leaves queued scene bytes intact. Integer translations reuse a revision when the cropped silhouette is unchanged. The [bounded model](verification/BoxShadow.tla) and [batch tests](tests/box_shadow.k) check 64 three-layer combinations for ordering, key conflicts and budget rollback.

## Domain contexts

| Context | Owns | Invariant |
| --- | --- | --- |
| [Shared](domain/shared.k) | Geometry, input values, scalar decoding | Rectangle hit tests include the minimum edges and exclude the maximum edges. |
| [State](domain/state.k) | Store, entity handles, attachment revisions, subscriptions, window state | A recycled slot invalidates its previous handle. Rebinding a model invalidates its previous view. |
| [Editing](domain/editing.k) | Editor, history, grapheme boundaries, visual carets and line plans | Logical indices address graphemes. UTF-16 conversion and validation happen before a replacement mutates history. |
| [Layout](domain/layout.k) | Tree, styles, grid tracks, paragraph measurements and list heights | A node has a positive unique ID and a parent that already exists. A fitted paragraph belongs to the measured width and editor revision. |
| [Interaction](domain/interaction.k) | Input dispatch, gestures, touch sessions, shortcuts, motion | Pointer release activates the captured target only while it remains enabled and under the pointer. |
| [Graphics](domain/graphics.k) | Paths, masks, SVG, PNG, image fitting, font outlines and OpenType glyph runs | Decoding or rasterizing an invalid resource leaves the last complete image intact. |
| [Typography](domain/typography.k) | Ordered font fallback, shared baselines, caret stops and truncation | A grapheme uses one face. A failed layout preserves the previous result. |
| [Accessibility](domain/accessibility.k) | Semantic tree, role, name, bounds and action target | A target belongs to one snapshot. Reusing the node ID in another snapshot cannot revive it. |

[Glyph runs](domain/graphics/opentype.k) own font-unit metrics and source byte intervals. [Typography](domain/typography/label.k) combines graphics metrics with editing boundaries to compute device coordinates. [Label presentation](presentation/font.k) turns the positioned glyphs into scene images. The [label fit model](verification/LabelFit.tla) checks prefix search with both monotone and nonmonotone widths. The [cluster model](verification/Clusters.tla) checks bounded cursor movement and byte coverage through nested ligature merges.

[Visual label layout](domain/typography/visual_label.k) resolves embedding levels in the editing domain before grouping adjacent graphemes by level and covering face. Graphics shapes each span in logical order. Typography then places whole groups in visual order, keeping attached marks with their bases. Mirroring uses a local byte map so presentation and hit testing still refer to the original string. The [visual group model](verification/VisualGroups.tla) checks caret order, coverage and uniqueness inside a resolved span.

The contexts share value types through [domain/shared](domain/shared). Layout consumes editing metrics, interaction uses layout hit targets and accessibility reads editor selections. Graphics and state do not require editing or presentation.

The [Arabic joining pass](domain/graphics/arabic.k) computes form masks by logical UTF-8 offset from [Unicode 17 joining types](https://www.unicode.org/Public/17.0.0/ucd/extracted/DerivedJoiningType.txt). Typography passes masks across face changes and recomputes them for each candidate prefix. Graphics applies composition, positional forms, required ligatures and contextual features in stages. Skipped marks keep their ligature component for anchor positioning. The [joining model](verification/ArabicJoining.tla) checks the incremental state against nearest nontransparent neighbors for sequences of four joining types.

The graphics domain normalizes axis settings once per font instance. CFF2 and metrics share an [ItemVariationStore](https://learn.microsoft.com/en-us/typography/opentype/spec/otvarcommonformats) evaluator. Region factors are reused between changes of the active variation index within a glyph. Typography and presentation consume the same instance for advances and outlines. The [variation model](verification/Variation.tla) checks a discrete two-axis example against tabulated weights and a constant side bearing.

The second avar stage uses one read-only coordinate snapshot for all output axes. The [axis mapping model](verification/AxisMapping.tla) checks both evaluation orders with reversed index rows and saturation. Layout resolves [variation indices](https://learn.microsoft.com/en-us/typography/opentype/spec/gpos) from the immediate value or anchor parent and rounds the difference of mark anchors once. Typography uses the same composition helper for coverage and shaping.

The typography domain separates Devanagari runs at script and face boundaries. Graphics applies [OpenType Devanagari](https://learn.microsoft.com/en-us/typography/script-development/devanagari) features in stages. It keeps source intervals for half forms and merges ranges when reordering crosses a consonant. The [reordering model](verification/Devanagari.tla) compares emitted positions against independent ranks and checks for loss or duplication. The [K test](tests/devanagari.k) covers the same 36 configurations with up to two visible halants, a left vowel, reph and up to two modifiers.

The shared domain owns [grapheme boundaries](domain/shared/grapheme.k) and [Unicode normalization](domain/shared/normalization.k). Recursive decomposition copies source spans, stable ordering moves each span with its scalar and composition takes their enclosing interval. The [bounded model](verification/Normalization.tla) compares stable ordering and blocking against source ranks and earlier retained marks for four marks in two classes. Graphics chooses a renderable canonical representation per grapheme before shaping the full run. Typography combines overlapping glyph advances before emitting caret stops. Editing retains the source bytes.

[TrueType variations](https://learn.microsoft.com/en-us/typography/opentype/spec/gvar) use the same normalized coordinates. The graphics domain infers missing deltas independently per contour and per tuple against the original design points. Component translations never participate in contour interpolation. Only the final glyph origin consumes the left phantom displacement. The [contour model](verification/ContourInference.tla) compares a cyclic sweep with a nearest-anchor search for every subset of four points and three shifts per point.

The graphics domain reads CFF data through borrowed file ranges. A bounded Type 2 interpreter keeps the operand stack across local and global calls. Each frame owns a cursor and end, and the caller receives a path only after the glyph completes. The [control-flow model](verification/CharString.tla) checks read bounds, stack depth and publication with two nested calls and eight steps. Both quadratic and cubic outlines feed the same presentation and atlas paths.

Graphics interprets [collection directories](https://learn.microsoft.com/en-us/typography/opentype/spec/otff#font-collections) and borrowed font tables. Typography owns family selection and the ordering of width, slant and weight. The [font matching model](verification/FontMatch.tla) compares numeric ranks to a grouped search at weight boundaries. The K tests check the full integer weight range. The caller supplies bytes and owns their lifetime, so matching needs no filesystem or platform access.

The graphics domain resolves cursive offsets in one traversal from the fixed end of each lookup. Contextual positioning shares the substitution rule matcher and bounds nested lookups by depth and operation count. The [cursive model](verification/CursivePosition.tla) checks baseline stability and anchor coincidence after each step in a three-glyph chain.

## Native window ownership

The application keeps window generations and [checks the surface root](application/surface.k) before routing events. The [window adapter](infrastructure/windows.k) creates a child process per graphics context. A launch nonce pairs its loopback stream with one parent surface. [Scene encoding](infrastructure/window_wire.k) sends drawing commands, points and bytes while retaining interaction and semantics in the parent. Decoding validates ranges before replacing the cached frame. An old transport can close only its own generation. The [surface model](verification/Surfaces.tla) exercises teardown, replay and slot reuse.

## Window geometry

[Window values](domain/state/geometry.k) distinguish desktop coordinates from render pixels. The [native adapter](infrastructure/macos/geometry.k) reads SDL3 window flags, logical bounds, drawable dimensions and display data. Handles stay local to the child. Each [surface](infrastructure/windows.k) validates ownership before forwarding a request. Acknowledgement schedules work. Only a fully decoded frame publishes a new geometry observation. Mode, display and scale changes invalidate the scene. The [codec](infrastructure/window_geometry.k) rejects invalid requests and replaces a display list only after checking the entire response, including unique IDs and a single primary display. The [geometry model](verification/WindowGeometry.tla) covers asynchronous mode application, display changes and replacement generations.

## Visibility and presentation

The [state domain](domain/state/window.k) keeps minimization and occlusion independent. [Surface preparation](application/surface.k) applies observations before input dispatch and layout. [AppKit](infrastructure/macos/visibility.k) returns a value snapshot. Missing observations leave the last known state intact. Explicit offscreen rendering bypasses native observations.

The child records a pending recovery even when it observes both cover and exposure between parent frames. Idle replay stays paused until the parent completes a visible frame. A deferred frame acknowledges the open request without requiring a cached scene. See [visibility invariants](verification/Visibility.tla) and the [child presentation model](verification/WindowPresentation.tla).

## Glyph texture ownership

The [graphics domain](domain/graphics/atlas.k) plans shelf placement and excludes pages used in the current frame from replacement. [Presentation](presentation/glyph.k) identifies a raster by face slot, glyph, scale, size and subpixel phase, and supplies a padded coverage mask. The [desktop adapter](infrastructure/glyphs.k) owns the textures. It publishes a tile only after upload succeeds and queues a label after resolving all its glyphs. The [atlas model](verification/Atlas.tla) checks that pending draws keep their expected content through reservation, failed uploads and frame submission.

## Text input ownership

The [editing domain](domain/editing/ime.k) tracks a provisional splice against the committed document. It owns UTF-16 conversion, selection adjustment, preedit and the single undo record on acceptance. The [composition model](verification/Composition.tla) compares nested provisional ranges to direct replacements. Presentation decorates the measured preview. The desktop adapter groups committed scalars, records focus at each event and cancels a pending mark on blur.

## Application transactions

- [View attachment](application/view.k) validates a live window, delegates revision changes to the store and requests redraws of both source and destination windows. Publication rechecks attachment after the callback because callbacks can close a window or move a view.
- [Input routing](application/input.k) resolves events in order. A focus change influences shortcuts later in the same frame. Blur cancels capture and terminates the batch. Start a new batch after regaining focus.
- [Accessible actions](application/accessible_actions.k) check snapshot identity, role and editor revision before handing the replacement to the editor. A platform bridge must publish a fresh snapshot after a change.

## Native accessibility

The [AppKit adapter](infrastructure/macos/accessibility.k) publishes one NSAccessibilityElement per semantic node. Parent-relative frames use window points with a bottom-left origin. The domain owns clipping, inherited enablement, pressable roles and editor offsets. The application rechecks the snapshot generation and editor revision. Native callbacks copy at most 4,096 requests and 1 MiB of text between drains. They never retain a K editor or application pointer. Closing the host restores the previous children only if the adapter still owns the installed root. The [bounded lifecycle model](verification/NativeAccessibility.tla) covers delayed native calls, editor revisions and external replacement.

The [multiwindow codec](infrastructure/window_accessibility.k) transfers presentation data to a child. The parent keeps the semantic generation and editor revisions. A successful publication advances the installation number on both sides. The child includes that number with every frame while a tree is installed. The parent discards stale or inactive requests, then dispatches through the same [application handlers](application/accessible_actions.k) as the single-window host. Each staged text edit is consumed once. The [transport model](verification/AccessibleTransport.tla) checks publication replacement, activation changes and duplicate delivery across two children.

## Composition input

The optional [macOS input adapter](infrastructure/macos/input.k) copies transient SDL3 preedit text on the main thread. It records each update against preceding key, button and text events. Before routing a frame, it checks the graphics event kinds and merges matching streams. A batch holds at most 4,096 updates, 1 MiB of provisional UTF-8 and 65,536 event markers. A mismatch or overflow cancels composition. Focus routing and consumption use the desktop host. The editor owns scalar conversion, UTF-16 selection, preview and undo. The [bounded model](verification/Preedit.tla) compares merged events and their target fields with direct delivery for streams of up to five events.

The [native child host](infrastructure/macos/window_host.k) installs one input adapter per process. The [window input codec](infrastructure/window_input.k) appends marks from successive polls, assigning each a unique index in the frame. The event sequence determines which field owns each mark. The parent checks dense indices, UTF-8, scalar ranges and the same mark and byte bounds as the child before routing. Only the native child holds window pointers. Candidate placement travels back to that child during the drawing phase. The [transport model](verification/MarkTransport.tla) checks event order, index continuity and isolation when a window is replaced.

## Menu ownership

The [interaction model](domain/interaction/menu.k) owns a parent-before-child list and a byte buffer for labels. The macOS adapter builds the complete menu offscreen and installs one process-wide snapshot. Native callbacks enqueue tagged item indices. The installation generation prevents a delayed callback from selecting the same index in a new menu. The [application handler](application/menu.k) separately verifies the window generation and activation before requesting a frame. No native callback holds a reference to the application or editor.

The [Dock adapter](infrastructure/macos/dock.k) shares the native item builder and generation counter with the main menu. It keeps a separate root, queue and lifetime for application commands. Its delegate proxy forwards callbacks to the previous delegate and restores that delegate on close only while the proxy still owns the slot. The [Dock model](verification/Dock.tla) checks callback isolation and delegate ownership over four installations, including external replacement.

The optional `kgpui.macos_windows` entry connects the portable child loop to a process-local AppKit menu. The [wire codec](infrastructure/window_menu.k) transmits validated labels and options. The parent retains application action IDs, which can exceed 32 bits. The child returns one-based item slots tagged with the number of preceding graphics events. Installation versions advance only after a successful change. The parent checks the source window and version before merging commands with the input stream. The [bounded model](verification/MenuTransport.tla) compares that merge to direct event dispatch.

## File drag ownership

[Interaction](domain/interaction/file_drop.k) owns the drag session and hit testing. [Application](application/file_drop.k) snapshots ordered paths for each batch and consumes a submission before checking the current layout. This prevents a rejected submission from being replayed after another layout change. The queue limits are 4,096 events, 4,096 path entries and 16 MiB of path data.

[AppKit](infrastructure/macos/file_drop.k) owns the destination view, originating mouse event and native session. It checks the sender sequence and re-reads the pasteboard at submission to detect changed paths. Native objects stay in the adapter. The [bounded model](verification/FileDrop.tla) checks stale sessions, path changes, target changes and single delivery.

The [window codec](infrastructure/window_files.k) sends target geometry to each process. The child owns AppKit handles, reuses its view across layout updates and serializes ordered path bytes into the next frame before accessibility requests. Only an acknowledged installation enables that section. The parent validates the frame and requests redraw even for an unfocused drop destination. Removal and closure clear pending data. The [window model](verification/WindowFiles.tla) checks ownership and exclusive delivery for two windows with two generations and one submission per generation.

## Clipboard ownership

The editing domain owns the bytes and offsets for each entry. The application layer waits for an acknowledged write before deleting a selection. The macOS adapter reads a snapshot into a temporary item, verifies the pasteboard change count, then replaces the destination. Text hashes associate GPUI metadata with the copied text. They do not authenticate its origin. Treat HTML, paths and image data as untrusted input. Native handles stay inside the adapter.

## Enforcement

Module composition lives in the layer and context entry files. Implementation files import only the standard modules allowed by [the dependency check](verification/layers.k). The check scans K declarations across lines, skips literals and nested comments, and rejects external package sources. Only the optional [AppKit ABI](infrastructure/macos/abi.k), [SDL window ABI](infrastructure/macos/sdl_abi.k) and [SDL input ABI](infrastructure/macos/input_abi.k) may declare foreign function pointer signatures. The checker matches each signature exactly. Only the macOS runtime, accessibility, menu, SDL, input and pasteboard adapters may import `ffi`. The shared namespace allows implicit references between loaded modules, so import checks alone are insufficient.

`make boundaries` also compiles selected consumers with a temporary package entry point exposing only the context or layer under test. Infrastructure is absent. This catches implicit references on the exercised paths. Include a focused consumer in that matrix when adding a context. Run `make test desktop` against the public facade and `make formal` for the protocol models.

## Spring playback

The [interaction domain](domain/interaction/motion.k) owns the oscillator state, transition matrix and playback rules. The [application player](application/spring_player.k) advances the previous target before accepting changes. It associates a single timer with a live window generation and suppresses scheduling while occluded. The presentation layer reads the sampled position. The [energy proof](verification/SpringEnergy.smt2) covers the continuous equation with nonnegative damping and positive stiffness and mass.

## Timeline playback

The [interaction domain](domain/interaction/animation.k) advances a timeline from explicit clock readings. It owns phase, easing, step boundaries and sequence handoff. The [application player](application/animation_player.k) supplies the app epoch and owns a window-scoped timer. An incidental repaint can bring a wakeup forward and cannot postpone an existing earlier wakeup for the same action. A handoff starts a fresh cadence. Occluded windows retain state without scheduling more frames. The [quotient proof](verification/PhaseRatio.smt2) checks one inductive step of overflow-safe multiplication and division. The [deadline proof](verification/StepDeadline.smt2) checks the first millisecond reaching the next step.

## Contextual key dispatch

The [keymap](domain/interaction/keymap.k) owns its predicate syntax, first-key index, binding precedence and active context data. The [router](application/key_router.k) associates pending input with a window generation, focus and map and context versions. The [desktop adapter](infrastructure/desktop.k) translates native events before default key handling and pumps timeouts on empty frames. The [bounded model](verification/KeyRouter.tla) checks conservation of strokes, invalidation and timer ownership for overlapping shortcuts. The [application test](tests/key_router.k) expands dispatched actions and compares 729 six-stroke inputs with their replay.

## Declarative view lifecycle

The [presentation layer](presentation/elements.k) owns element values and copies labels and accessible names into a per-view byte buffer. A render builds a draft, validates its records and asks the domain tree to rebuild. Failed declarations leave the previous view, layout and input state intact. The domain matches stable IDs on rebuild, keeps eligible focus and capture, and clamps scroll offsets. The desktop adapter refreshes hover from the pointer after layout. Headless callers can dispatch a pointer update when geometry changes.

The caller owns the tree, scene, semantics and interaction state. Keep one tree paired with each view. Use `mount_elements_with` to configure layout constraints on the draft before layout while preserving its IDs and parents. Paint callbacks run after each visible element's background and label and before its focus ring. Reserve element IDs as texture keys for quad rasterization. Check the paint return value before presenting the scene. Accessibility snapshots flatten anonymous groups, omit hidden elements and restrict interaction to the active scope.

The [bounded rebuild model](verification/ElementRebuild.tla) explores two child IDs, one scroll container, eligibility changes and duplicate declarations. The [K tests](tests/elements.k) exercise the actual layout, input, paint and accessibility paths.

## Input propagation

[Domain routing](domain/interaction/routed.k) resolves enabled hit targets and computes the part of a path entered or left within the active modal scope. [Application routing](application/routed_input.k) delivers each physical input, applies uncanceled defaults, announces hover and focus changes, then offers a pending activation as a cancelable click. The desktop adapter translates native events and records edit destinations in order. The presentation layer reads the resulting state for nested hover and focus styles.

The [release model](verification/RoutedInput.tla) checks phase order, scope isolation, independent stop and prevent flags, capture cleanup and click eligibility. The K release matrix exercises all stop positions and cancellation masks with the pointer inside or outside a three-level tree, both with and without a modal scope.

## Prepaint measurement

The [layout domain](domain/layout/child_bounds.k) derives window coordinates from the laid-out tree. It follows declaration links to keep hidden and positioned child slots stable. The [presentation pass](presentation/prepaint.k) validates traversal overrides and snapshots all requested geometry before calling listeners. An explicit stack handles deep trees. Children finish before parents. Custom traversal keeps the measurement slices, paint order and hit targets unchanged. Callback mutations cannot alter pending snapshots in the same pass.

The desktop adapter retains an animation request across presentation. Multi-window consumers can use the application window's existing `request_frame` operation when a pass requests redraw. The [bounded model](verification/Prepaint.tla) and [implementation matrix](tests/prepaint.k) cover sibling permutations, hidden subtrees and redraw aggregation. The implementation also exercises invalid orders, nested scrolling and a 10,000-level tree.

## Programmatic scrolling

The [layout domain](domain/layout/scroll.k) owns scroll requests, bounds, index lookup and clamping. A handle resolves a stable element ID against its tree. Layout invalidates the lazily built child index. Translation preserves it unless a pinned overlay needs a fresh geometry pass. Ordered nonoverlapping rows use binary search after indexing. Hidden and overlapping layouts use a scan. Rebuild validates the draft before dropping requests for removed containers or committing new commands.

[Surface preparation](application/surface.k) consumes programmatic redraws before routing input. Desktop and multi-window adapters share this operation. The [bounded lifecycle model](verification/ScrollHandle.tla) covers attachment, rollback, command replacement and deferred rows. [Exact real arithmetic](verification/ScrollReveal.smt2) checks minimum motion and oversized items. The [K tests](tests/scroll.k) exercise actual geometry, horizontal and reversed layouts, pinned panels and anchor restoration.

## Virtual list state and mounting

The [list controller](domain/layout/virtual_list.k) uses a caller-owned [height index](domain/layout/list.k). It retains double-precision offsets until converting viewport-relative coordinates for painting. Measurement batches validate all heights before replacing runs. Normal updates preserve a logical row and its inset, active scrollbar drags preserve proportional travel and tail following pins the trailing edge.

The [row adapter](presentation/virtual_rows.k) mounts a clipped range of element subtrees. The [application router](application/routed_input.k) consumes wheel events only when the list moves, allowing an outer viewport to handle remaining events at a boundary. Consumers own row data and stable IDs across unmounts. The [tail model](verification/VirtualList.tla) checks pause, resume and content changes with a two-unit viewport. The [alignment proof](verification/ListAlignment.smt2) checks center positioning and vertical reflection over exact real coordinates.

## Keyboard traversal

The [layout domain](domain/layout/tab.k) assigns ranks to active focus targets. Each distinct path of group indices has a shared prefix entry. An iterative traversal orders signed indices, shorter paths and equal-path ties without changing hit-test or paint order. Plain ungrouped trees with zero indices skip the ranking pass. Programmatically focusable non-stops retain a rank so navigation can start from them. The input use case supplies the cached permutation, while a standalone target slice can derive the same destination from its ranks.

The [traversal model](verification/TabTraversal.tla) compares cyclic distances to a circular scan for five targets under two scopes. The [distance proof](verification/TabDistance.smt2) checks rank uniqueness, wraparound and reversal for arbitrary nonempty rank sets. The [K matrix](tests/tab.k) exercises both dispatch paths and direct tree navigation. The desktop adapter also reveals the focused target and updates pointer hover after programmatic movement.

## Deferred and anchored overlays

The [layout overlay module](domain/layout/overlay.k) owns anchor placement, validation and tree registration. `layout_geometry` runs the base preorder pass first, postpones visible deferred subtrees into a pending set, then emits pending subtrees in ascending `(priority, sequence)` order with clip masks reset to the window viewport. Nested deferred nodes are discovered only when their parent emits, guaranteeing every emitted parent precedes its children while preserving logical parent pointers for propagation, `focus_within`, `tab_group` and modal scopes. Deferred and anchored nodes do not extend ancestor scroll limits and trigger a fresh geometry pass on scroll translation.

The [presentation builders](presentation/overlay.k) expose declarative chaining on `Element` and validate non-root placement, nonnegative priority and finite anchor parameters before commit. `describe_elements` attaches deferred overlays to the window root so clipped or scrolled logical parents do not drop visible overlays from accessibility snapshots. The [bounded model](verification/DeferredOverlay.tla) verifies non-duplication, hidden-ancestor suppression, parent-before-child ordering and base-before-deferred ordering across priorities and nested deferred nodes. The [real-arithmetic proof](verification/AnchoredOverlay.smt2) verifies margin containment, viewport containment, exact fitting placement and `SwitchAxis` flipping. The [unit matrix](tests/overlay.k) and [GPU test](tests/overlay_gpu.k) verify layering, clip escape, hit precedence, wheel routing, focus traversal and outside dismissal.

## Action dispatch, drag-and-drop, group styling, globals and rich text

* [Action dispatch](domain/interaction/action_dispatch.k) and [element actions](application/element_actions.k) derive `KeyContexts` from the focused ancestor path (preserving `stack.version` while unchanged so multi-stroke chords survive) and deliver semantic actions Capture → Bubble within the active modal scope. Verified by [ActionDispatch.tla](verification/ActionDispatch.tla) and [element_actions.k](tests/element_actions.k).
* [In-app drag and drop](domain/interaction/drag_drop.k) implements an `Idle → Armed → Active` state machine with squared-distance threshold, compatible-kind + `can_drop` filtering, z-ordered overlay precedence, and blur/unmount reconciliation. Verified by [DragDrop.tla](verification/DragDrop.tla) and [DragThreshold.smt2](verification/DragThreshold.smt2).
* [Named group styling and visibility](presentation/styled.k) resolves nearest-ancestor groups with strict state-fill precedence and layout-preserving `invisible()`. Verified by [GroupStyle.tla](verification/GroupStyle.tla) and [styled_parity.k](tests/styled_parity.k).
* [Reactive globals](domain/state/globals.k) and [window appearance](application/globals.k) coalesce notifications per live window observer, prune closed windows, and guard reentrancy. Verified by [GlobalObserve.tla](verification/GlobalObserve.tla) and [globals_appearance.k](tests/globals_appearance.k).
* [StyledText](domain/editing/styled_text.k) partitions UTF-8 byte ranges into disjoint covering runs with deterministic overlap merging and `InteractiveText` hit-testing. Verified by [StyledText.smt2](verification/StyledText.smt2) and [styled_text.k](tests/styled_text.k).
* [TestDriver](application/test_harness.k) coordinates `App`, `Tree`, `State`, `Keymap`, `KeyRouter`, `DragSession`, and a simulated clock for full-stack headless and GPU E2E tests ([enterprise_e2e.k](tests/enterprise_e2e.k), [enterprise_e2e_gpu.k](tests/enterprise_e2e_gpu.k)). See [docs/GPUI_PARITY_GA.md](docs/GPUI_PARITY_GA.md).
