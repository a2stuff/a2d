
# How icons get assigned to files

## Step 1: File -> `IconType`

DeskTop defines a series of `ICTRecord` structures, which are
processed to yield a member of the `IconType` enumeration.

Each `ICTRecord` includes properties to match (suffix, type, auxtype,
blocks) and the `IconType` enumeration member to assign the icon if
matched.

* `src/lib/determine_icon_type.inc` - defines `ICRecord` and helper macros
* `src/lib/determine_icon_type.s` - has the code for matching
* `src/lib/icon_type_records.s` - has the table (included by `src/desktop/main.s`)

## Step 1a: Small Icons

In "small icon" and list views, DeskTop then uses
`icontype_to_smicon_table` to map the `IconType` produced above to a
handful of additional `IconType` entries used specifically for small
icons.

Using distinct `IconType` entries for small icons keeps the icon code
simpler - it doesn't need to know about the view type for most places
in the rendering paths.

## Step 2: `IconType` to `IconResource`

IconTK is initialized with a table mapping `IconType` (by index) to
`IconResource` record addresses.

The `IconResource` structure itself points at the bitmaps used for
icons, including the main bitmap and the mask. IconTK uses this to
render. Note that the `IconResource` itself doesn't include the
bitmap/mask, it just references those.

* `src/toolkits/icontk.inc` - defines `IconResource` and helper macros
* `src/desktop/res.s` - defines `type_icons_table`

This three-step indirection, first file to `IconType` via `ICTRecord`,
and then `IconType` to `IconResource` via `type_icons_table`, then
from `IconResource` to bitmap/mask via pointers, is designed to save
memory. Multiple `IconType` records can point at the same
`IconResource`, even though the types might be handled separately.
Similarly, multuple `IconResource` records can reference the same
bitmaps (e.g. all the "turned page" icons can use the same mask).

# How file handlers get invoked

DeskTop internally uses a table called `invoke_table` indexed by
`IconType` with `InvokeTable` entries. Each defines a handler proc
pointer and an optional path, e.g. for an interpreter application.

An `IconEntry`'s type is not used for this, however; small icons
aren't distinguishable, and the code needs to handle arbitrary paths
anyway, so the `IconType` is re-derived from the file as needed.
