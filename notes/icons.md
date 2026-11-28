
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

## Step 2: `IconType` to `IconResource`

IconTK is initialized with a table mapping `IconType` (by index) to
`IconResource` record addresses.

The `IconResource` structure itself points at the bitmaps used for
icons, including the main bitmap and the mask. IconTK uses this to
render.

* `src/toolkits/icontk.inc` - defines `IconResource` and helper macros
* `src/desktop/res.s` - defines `type_icons_table`

