<!--
## Unreleased
### Enhancements:
### Bug Fixes:
### Doc Fixes:
-->

## Unreleased

### Enhancements:

- PR-52 Masato Ikeda <masato.ikeda@gmail.com> Add MongoDB 6.0 and 7.0 to CI
- PR-53 Masato Ikeda <masato.ikeda@gmail.com> Add Ruby 3.2 to CI matrix
- PR-54 Masato Ikeda <masato.ikeda@gmail.com> Add Ruby 3.3 to CI matrix
- PR-57 Masato Ikeda <masato.ikeda@gmail.com> Add Ruby 3.4 to CI matrix
- PR-59 Masato Ikeda <masato.ikeda@gmail.com> Add MongoDB 8.0 to CI matrix
- PR-64 Masato Ikeda <masato.ikeda@gmail.com> Add Ruby 4.0 to CI matrix

### Bug Fixes:

- Fix merging of criteria for the same field, e.g. `where(:bar.nin => [1]).where(:bar => 4)`. Conditions which can not be combined
  without changing their meaning are now kept as separate `$and` clauses instead of being turned into `$in`, and merging no longer
  modifies the criteria being merged. (mongomapper/mongomapper#727)
