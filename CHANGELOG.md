<!--
## Unreleased
### Enhancements:
### Bug Fixes:
### Doc Fixes:
-->

## Unreleased

### Enhancements:

- Antsiscool Add `Query#read_preference` to choose which members of a replica set to read from, by mode (`read_preference(:secondary_preferred)`) or with options (`read_preference(:mode => :secondary, :tag_sets => [...])`)

### Bug Fixes:

- Antsiscool Fix `explain` raising a TypeError when the `:read` option is set
- Antsiscool Use the `:read` option in `distinct`, which ignored it

### Doc Fixes:

## 0.9.0 (2026-12-27)

### Enhancements:

- PR-52 Masato Ikeda <masato.ikeda@gmail.com> Add MongoDB 6.0 and 7.0 to CI
- PR-53 Masato Ikeda <masato.ikeda@gmail.com> Add Ruby 3.2 to CI matrix
- PR-54 Masato Ikeda <masato.ikeda@gmail.com> Add Ruby 3.3 to CI matrix
- PR-57 Masato Ikeda <masato.ikeda@gmail.com> Add Ruby 3.4 to CI matrix
- PR-59 Masato Ikeda <masato.ikeda@gmail.com> Add MongoDB 8.0 to CI matrix
- PR-64 Masato Ikeda <masato.ikeda@gmail.com> Add Ruby 4.0 to CI matrix
- PR-69 Scott Taylor <3690+smtlaissezfaire@users.noreply.github.com> Add JRuby 10.0 and Ruby 4.1 to CI matrix
- Scott Taylor <3690+smtlaissezfaire@users.noreply.github.com> Add `Plucky.safe_duplication`, which enables the bug fixes below. It defaults to `false`, which keeps the existing behavior
- Scott Taylor <3690+smtlaissezfaire@users.noreply.github.com> Add `Query#hint` to force the use of an index, by name (`hint("name_1")`), spec (`hint(:name => 1)`) or fields (`hint(:name, :age)`). Reworks PR-41 by sethjeffery
- PR-67 Antsiscool, Scott Taylor <3690+smtlaissezfaire@users.noreply.github.com> Support all Enumerables of ids (Set, Enumerator, Range, etc.) in `find`. A Hash is still a single id
- PR-40 miyucy <https://github.com/miyucy> Support Ranges as criteria, e.g. `where(:age => 18..30)` or `where(:created_at => from...to)`, including beginless and endless ranges. Reworked from the original pull request, which this replaces
- Scott Taylor <3690+smtlaissezfaire@users.noreply.github.com> Add `Plucky.and_on_key_conflict`, which makes conditions on the same key AND instead of OR when chaining `where` or merging, like ActiveRecord: `where(:a => 1).where(:a => 2)` becomes `{:$and => [{:a => 1}, {:a => 2}]}` instead of `{:a => {:$in => [1, 2]}}`. It defaults to `false`, which keeps the existing behavior (#49)

### Bug Fixes:

- Fix merging of criteria for the same field, e.g. `where(:bar.nin => [1]).where(:bar => 4)`. Conditions which can not be combined
  without changing their meaning are now kept as separate `$and` clauses instead of being turned into `$in`, and merging no longer
  modifies the criteria being merged. (mongomapper/mongomapper#727)

These only apply when `Plucky.safe_duplication = true` (the default is `false`):

- Scott Taylor <3690+smtlaissezfaire@users.noreply.github.com> Do not convert the caller's Time objects to UTC in place (frozen Times now work)
- Scott Taylor <3690+smtlaissezfaire@users.noreply.github.com> Store a copy of Arrays given as criteria, so later changes to them do not affect the query
- Scott Taylor <3690+smtlaissezfaire@users.noreply.github.com> Do not share nested criteria, options and object ids between a query and its copies
- Scott Taylor <3690+smtlaissezfaire@users.noreply.github.com> Do not modify the options hash given to `paginate`
- Scott Taylor <3690+smtlaissezfaire@users.noreply.github.com> Support comma separated Strings in `fields`/`projection` and a single Array in `sort`/`order`
