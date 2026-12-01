## Organization styling

The files in this directory are versionless organization-wide settings. The repository owns styling only. Consumer repositories supply badge text, values, icons, links, and destinations.

`badges.json` selects the provider and active theme. Both the organization configuration and a theme can declare a `properties` object and numbered style slots inside `groups`. A consumer selects a slot such as `community.3`. Slot numbers remain stable when themes change; the organization does not assign text or repository-specific meaning to them.

```json
{
  "properties": {
    "variant": "secondary",
    "radius": 6
  },
  "groups": {
    "community": {
      "3": {
        "color": "269653"
      }
    }
  }
}
```

Property names follow the selected provider's API where possible. New styling properties can be supplied without changing the theme schema. The consumer and provider adapter determine supported properties and their serialization; do not silently discard unsupported settings or send content, credentials, or arbitrary request destinations as styling.

Resolve properties in order: organization defaults, theme defaults, organization group slot, theme group slot. Later properties replace earlier properties by key; arrays and objects are replaced as a whole. A slot must exist in either configuration or theme. Each interchangeable theme should provide the same set of theme-controlled slots. Shared slots (such as the neutral legal slot) may live in the organization settings instead.

### Color values

A color property accepts a provider-native string (hex, named color, CSS color, or native color expression supported by the provider), or a structured multi-stop color. For example:

```json
{
  "color": {
    "type": "linear",
    "angle": 90,
    "stops": [
      { "color": "#b3132c", "position": 0 },
      { "color": "#ffe097", "position": 0.45 },
      { "color": "#138347", "position": 1 }
    ]
  }
}
```

Positions are normalized from 0 to 1 along the gradient. Explicit positions must be nondecreasing; omitted positions are interpolated evenly between adjacent explicit positions, with omitted endpoints at 0 and 1. Angles use CSS degrees; radial and conic geometry beyond the common fields can be introduced as provider-specific properties. A renderer must preserve the declared positions and geometry or reject the value if the provider cannot represent them. Shieldcn's native `gradient` parameter can also be supplied directly as a string when its own format suffices. The current themes only use single solid colors, with no split style.

### Validation and consumption

JSON Schemas are under [schema/](../schema/). The property bag is deliberately extensible; the schema checks common property types and excludes content fields. Adapters are responsible for checking provider capability, supported color syntax, and multi-stop constraints beyond JSON Schema.

Resolve the current trusted organization configuration once per render. There are no release versions or schema-version fields; consumers may record the Git commit used for reproducibility. GitHub does not automatically refresh existing rendered Markdown or uploaded assets when the theme changes. Consumers need a refresh mechanism or a centrally hosted badge endpoint.

See the [Shieldcn API reference](https://shieldcn.dev/docs/api-reference) for native property names.
