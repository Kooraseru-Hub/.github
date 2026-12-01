## Badge configuration

`badges.json` selects a provider and a theme independently. A theme is data, not an implementation of a badge provider.

Consumers reference a stable slot such as `community.3` or `documentation.1`. The slot's category and number are independent of the active theme. Each theme supplies the same slots as two six-digit RGB values, without a leading hash: the first for the label block and the second for the value block.

For example, `community.3` represents forks and `community.4` represents contributions. Changing the theme changes the colors without editing any project content. Equivalent statuses intentionally reference the same slot. Do not reuse a slot for unrelated badges.

```json
{
  "label": "contribute",
  "value": "plz",
  "icon": "lu:HandHelping",
  "color": "community.4"
}
```

The above is a conceptual consumer descriptor; label, value, icon and destination belong to the consumer. Provider adapters translate that descriptor and resolved color pair into URLs or SVGs. For Shieldcn the adapter uses split badges. The `legal.1` slot is a fixed neutral style and bypasses theme colors. Theme names and decorative motifs do not appear in consumer slot identifiers.

To switch themes, edit the `theme` property in `badges.json`. New themes must cover every declared slot. Add providers by registering an adapter in the shared rendering implementation and configuring it here. Do not assume a new provider supports Shieldcn's URL syntax.

A consuming workflow should resolve the organization's configuration at one immutable commit per run and record the revision used. Use the trusted configuration ref, not a copy supplied by untrusted PR code. Changing a theme affects subsequent renders. Existing README images, PR summaries and uploaded DevForum artwork need regeneration or a centrally hosted badge endpoint that resolves slots at request time; GitHub does not automatically propagate arbitrary files from this repository.

The configuration is established here; consumer integration and automatic cross-repository refresh are separate tasks.
