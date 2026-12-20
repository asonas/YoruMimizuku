# Project context

This is an Elyx design project. `.elyx` files contain the designs, and
`elyx.json` contains project settings.

## About this project

YoruMimizuku is a native macOS and Windows AT Protocol client. Start at `screens/desktop.elyx`, `screens/desktop.md` and `IMPLEMENTATION.md`. Preserve light and dark appearances, the central reading position and the independent right detail pane.

Design from the AT Protocol data available to the signed-in viewer. Check the relevant Lexicon (including Bluesky app.bsky.*), endpoint, permissions and actual Swift/C# mappings before adding fields or actions. Document missing mappings and optional, unavailable, stale or restricted states; never fabricate metrics, infer private relationships or treat missing counts as zero. Distinguish local state and derived values from server fields. Use DID for identity, handle for display.

Give content priority over metadata and actions. Use familiar pictograms for secondary actions with tooltips, keyboard support and accessible names. Keep concise text for ambiguous choices or important consequences. Do not repeat the same verb on every menu item.

## Structure

A sensible structure to follow when creating components is to place them in directories like these:
    controls/
    blocks/
    screens/
    flows/
    resources/
        assets/
        fonts/

- 'controls' contains buttons, toggles, text fields, and other small interface elements.
- 'resources/assets' contains images and icons, and 'resources/fonts' contains fonts.
- 'blocks' contains larger reusable pieces such as dialogs, popovers, navigation bars, and panels.
- 'screens' contains the complete windows or pages that make up the product.
- 'flows' brings screens together to explain a journey or product behavior.

## Working in this project

- Follow the patterns in existing `.elyx` files.
- Preserve the project's established design language and conventions.
- Keep this file current as the project evolves.
