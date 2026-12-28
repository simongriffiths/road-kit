---
name: oracle-mle
description: Known problems with JavaScript in Oracle Database (MLE). Use before writing or debugging an MLE module, a call specification, or PL/SQL that passes JSON to MLE.
---

# JavaScript in Oracle (MLE)

Each entry says what fails, why where that is known, and what to do. The database entries were tested on
Oracle AI Database 26ai (23.26.3.2.0) unless the entry says otherwise. They are findings from real builds,
not Oracle documentation, so test an entry on your own version before you design around it.

## Call specs cannot declare default values (`PLS-00255`)

Neither the package spec's declaration nor the body's `AS MLE MODULE ... SIGNATURE ...`
implementation can use `DEFAULT`, although an ordinary PL/SQL function or procedure in the same
package can. Every caller must pass all arguments, with `NULL` for those that do not apply. We did
not find this in Oracle's MLE JavaScript guide; the compile error showed it.

## A plain array or object returns correctly as native `JSON`

A JavaScript function can return a plain array or object, without `JSON.stringify()`, when the call
spec's return type is the native `JSON` type. `BLOB` and `CLOB` returns do need explicit
serialisation in the JavaScript. Check the declared return type before adding `JSON.stringify()`.

## rrule.js's `tzid` option can give wrong times across a clock change

The library adjusts each occurrence by comparing it formatted in the JavaScript engine's default
timezone with the same occurrence formatted in the target `tzid`, and applying the difference
(traced through `iter/index.js`, `rezoneIfNeeded`, `dateutil.js` and `dateInTimeZone`). If the two
timezones are the same, the difference is zero and no adjustment is made. There is no error, and the
unadjusted value is labelled as correct. MLE's default timezone was `Europe/London` on the instance
tested, which was also the application's target timezone.

Setting `tzid` on `RRuleSet` instead of `RRule` has no effect on `RRULE` expansion. It adjusts only
explicit `RDATE` and `EXDATE` entries.

**Fix:** do not pass `tzid` to rrule. Use rrule for calendar-field arithmetic only, then find each
occurrence's UTC instant with a library that handles IANA timezones, such as luxon, applied to the
UTC-labelled fields. Keep a test that checks that the local time stays the same across a clock change,
because a new rrule version or a differently configured host could bring the fault back.
