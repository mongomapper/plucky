# Plucky

A thin layer over the ruby driver that allows you to quickly grab hold of your data (pluck it!).

Used as a query selector inside of MongoMapper.

## Install

```
gem install plucky
```

## Examples

See `examples/query.rb`.

Ranges can be used as criteria, and are converted to `$gte` and `$lte` (or `$lt` if the end is excluded):

```ruby
query.where(:age => 18..30)           # {:age => {:$gte => 18, :$lte => 30}}
query.where(:created_at => from...to) # {:created_at => {:$gte => from, :$lt => to}}
query.where(:age => 18..)             # {:age => {:$gte => 18}}
```

## Configuration

### `Plucky.safe_duplication`

Defaults to `false`, which keeps the behavior of previous versions. To enable it, set it once when your application boots:

```ruby
Plucky.safe_duplication = true
```

When enabled:

* Times given as criteria are no longer converted to UTC in place, so the caller's `Time` is not changed and frozen Times work.
* Arrays given as criteria are copied, so changing the Array later does not change the query.
* Copies of a query (`dup`, `clone`, and every chained method, such as `where`) no longer share nested Arrays, Hashes and object ids with the original.
* `paginate` no longer deletes `:page`, `:per_page` and `:total_entries` from the options Hash it is given.
* `fields`/`projection` split a comma separated String, e.g. `fields("name, age")`, and `sort`/`order` accept a single Array, e.g. `sort([:name.desc, :age])`.

### `Plucky.and_on_key_conflict`

Defaults to `true`: all conditions on the same key have to match, like in ActiveRecord. In previous versions, plain values and `$in` on the same key were combined into a single `$in`, which matches any of the values. To restore that behavior, set it to `false` once when your application boots:

```ruby
Plucky.and_on_key_conflict = false
```

| | `true` (default) | `false` |
| --- | --- | --- |
| `where(:a => 1).where(:a => 2)` | `{:$and => [{:a => 1}, {:a => 2}]}` | `{:a => {:$in => [1, 2]}}` |
| `where(:a => [1, 2]).where(:a => [2, 3])` | `{:$and => [{:a => {:$in => [1, 2]}}, {:a => {:$in => [2, 3]}}]}` | `{:a => {:$in => [1, 2, 3]}}` |

When enabled (the default):

* Plain values and `$in` on the same key are kept as separate clauses of a top level `$and`. If the field is an Array, different elements can match each of them.
* Different documents and different `$elemMatch` on the same key are also kept separate, instead of combining their fields, as is the same `$regex` with different `$options`.
* Conditions that mean the same when combined still are, e.g. `where(:a.gt => 1).where(:a.lt => 5)` or `where(:a.nin => [1]).where(:a.nin => [2])`, and identical conditions are not repeated.
* This applies to `where`, `filter` and `merge`. Setting a key (`query[:a] = 1`) or giving criteria to a finder (`query.all(:a => 1)`, `query.find(id)`) still replaces the condition on that key.

## Notes

- if you are using Ruby >= 3.4 and Rails <= 7.0, you'll need to add the bigdecimal gem to your Gemfile

## Help

https://groups.google.com/forum/#!forum/mongomapper

## Contributing

* Fork the project.
* Make your feature addition or bug fix.
* Add tests for it. This is important so I don't break it in a future version unintentionally.
* Commit, do not mess with rakefile, version, or history. (if you want to have your own version, that is fine but bump version in a commit by itself I can ignore when I pull)
* Send me a pull request. Bonus points for topic branches.

## Copyright

Copyright (c) 2010-2020 MongoMapper. See LICENSE for details.

## Contributors

MongoMapper/Plucky is:

* John Nunemaker
* Chris Heald
* Scott Taylor

With contributions from:

* Frederick Cheung
