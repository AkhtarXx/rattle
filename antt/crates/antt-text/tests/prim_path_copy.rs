// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

//! `Copier` followed by `show::layout` prints what `crate::print::Printer` prints, byte for byte,
//! for a path type under a binder named `Path`: core text's `Path` is a keyword that no quoted
//! binder hides, while the surface text still writes `Prim.Path` (or `package.Prim.Path` where
//! `Prim` is hidden too). Each printed body reads back as the same definition.

#[path = "common/judged.rs"]
mod judged;
use antt_text::door; // used by common/judged.rs

const UNLIMITED: antt_terms::StackBudget = antt_terms::StackBudget::UNLIMITED;
use antt_text::copy::{Copier, NOTHING_WRITTEN};
use antt_text::names::{text_label, text_name};
use antt_text::print::{Names, Printer};
use antt_text::show::{NameWriter, Syntax, layout, layout_as};
use antt_text::{Item, Session};

const TEXT: &str = include_str!("prim_path_case.core.antt");
const N_DATA: &str = "data N : Type 0 where\n  z : N\n\n";
const PRIM_PATH: &str =
    "\"Prim.Path\" {ℓ} : (A : Type ℓ) → A → A → Type ℓ\n\"Prim.Path\" = λ A a b. Path A a b\n\n";

fn fresh_session() -> Session {
    Session::with_globals(judged::judged(antt_terms::Globals::on(UNLIMITED)))
}

/// The printed text, the copy's text, and the copy itself, asserting that the two texts agree.
fn shown_alike(
    s: &Session,
    d: antt_terms::syntax::DefId,
    t: antt_terms::syntax::TmId,
    write: Option<(NameWriter, NameWriter)>,
    hides_path: bool,
    hidden: &[std::sync::Arc<str>],
) -> (String, String, antt_text::show::Term) {
    let def = s.globals().def(d).expect("admitted");
    let levels = def.level_names.to_vec();
    let mut printer = Printer::of(s.globals(), UNLIMITED).with_level_names(levels.clone());
    let mut copier = Copier::of(s.globals(), UNLIMITED).with_level_names(levels.clone());
    if let Some((names, labels)) = write {
        printer = printer.writing_names(names).writing_labels(labels);
        copier = copier.writing_names(names);
    }
    if hides_path {
        copier = copier.knowing_what_hides_the_prelude(Box::new(|word| word == "Path"));
    }
    let mut taken = Names::default();
    for n in &levels {
        taken.push(n.clone());
    }
    printer.collect_fixed_names(t, &mut taken);
    let floor = taken.len();
    let printed = printer.term_under(&mut taken, floor, t);
    let copy = copier.term_under(&mut taken, floor, hidden, NOTHING_WRITTEN, t);
    let shown = layout(
        &copy.with_numerals_written_out(),
        write.map(|w| w.0),
        write.map(|w| w.1),
    );
    assert_eq!(shown, printed);
    (printed, shown, copy)
}

#[test]
fn a_path_type_under_a_variable_named_path_is_written_alike() {
    let mut s = Session::with_globals(judged::judged(antt_terms::Globals::on(UNLIMITED)));
    s.load(TEXT).expect("admitted");
    let d = (s.items().iter())
        .filter_map(|i| match i {
            Item::Def(d) => Some(*d),
            _ => None,
        })
        .last()
        .expect("f");
    let body = s.globals().def(d).unwrap().body.term().expect("a body");
    let printer = Printer::of(s.globals(), UNLIMITED)
        .writing_names(text_name)
        .writing_labels(text_label);
    let copier = Copier::of(s.globals(), UNLIMITED).writing_names(text_name);
    let mut taken = Names::default();
    printer.collect_fixed_names(body, &mut taken);
    let floor = taken.len();
    let printed = printer.term_under(&mut taken, floor, body);
    let copy = copier.term_under(&mut taken, floor, &[], NOTHING_WRITTEN, body);
    let shown = layout(
        &copy.with_numerals_written_out(),
        Some(text_name),
        Some(text_label),
    );
    println!("printer: {printed}\ncopy:    {shown}");
    assert_eq!(shown, printed);
}

/// With the core-text writer, a quoted binder `"Path"` does not hide the keyword `Path`, and
/// without a writer neither side quotes either; in both the path type is written `Path N z z`.
/// The text with the writer reads back.
#[test]
fn a_path_type_under_a_variable_named_path_reads_back() {
    let mut s = fresh_session();
    s.load(TEXT).expect("admitted");
    let d = s.globals().lookup("f").expect("f");
    let body = s.globals().def(d).unwrap().body.term().expect("a body");
    let (printed, shown, _) = shown_alike(&s, d, body, Some((text_name, text_label)), false, &[]);
    assert!(
        printed.contains("Path N z z") && !printed.contains("Prim.Path"),
        "{printed}"
    );
    let (bare, _, _) = shown_alike(&s, d, body, None, false, &[]);
    assert!(
        bare.contains("Path N z z") && !bare.contains("Prim.Path"),
        "{bare}"
    );
    let mut again = fresh_session();
    again
        .load(&format!("{N_DATA}f : N → N\nf = {shown}\n"))
        .expect("the printed body reads back");
}

/// A label, a `where`-bound function or a file's own `Path` hides the bare word `Path` in the
/// surface text, which then writes `Prim.Path`; core text still writes the keyword `Path`, which
/// matches the plain printer and reads back.
#[test]
fn a_hidden_prelude_path_is_written_prim_in_surface_only() {
    let mut s = fresh_session();
    s.load(&format!(
        "{N_DATA}g : N → N\ng = λ x. (the (Path N z z) (⟨_⟩ z)) @ 0\n"
    ))
    .expect("admitted");
    let d = s.globals().lookup("g").expect("g");
    let body = s.globals().def(d).unwrap().body.term().expect("a body");
    let (printed, shown, copy) = shown_alike(&s, d, body, Some((text_name, text_label)), true, &[]);
    assert!(
        printed.contains("Path N z z") && !printed.contains("Prim.Path"),
        "{printed}"
    );
    let surface = layout_as(
        Syntax::Surface,
        &copy.with_numerals_written_out(),
        None,
        None,
    );
    assert!(surface.contains("Prim.Path N z z"), "surface: {surface}");
    let mut again = fresh_session();
    again
        .load(&format!("{N_DATA}g : N → N\ng = {shown}\n"))
        .expect("the printed body reads back");
    // (a name that the copier was told of hides the bare word as a label or a `where`-bound function does)
    let copier = Copier::of(s.globals(), UNLIMITED)
        .writing_names(text_name)
        .hidden_by([std::sync::Arc::from("Path")].into());
    let mut taken = Names::default();
    let printer = Printer::of(s.globals(), UNLIMITED)
        .writing_names(text_name)
        .writing_labels(text_label);
    printer.collect_fixed_names(body, &mut taken);
    let floor = taken.len();
    let hidden_printed = printer.term_under(&mut taken, floor, body);
    let hidden_copy = copier.term_under(&mut taken, floor, &[], NOTHING_WRITTEN, body);
    let hidden_shown = layout(
        &hidden_copy.with_numerals_written_out(),
        Some(text_name),
        Some(text_label),
    );
    assert_eq!(hidden_shown, hidden_printed);
    let hidden_surface = layout_as(
        Syntax::Surface,
        &hidden_copy.with_numerals_written_out(),
        None,
        None,
    );
    assert!(
        hidden_surface.contains("Prim.Path N z z"),
        "surface: {hidden_surface}"
    );
}

/// Where a binder named `Prim` hides the prelude's module too, the surface text writes
/// `package.Prim.Path`; core text still writes `Path`, and both read back.
#[test]
fn a_path_type_under_variables_named_prim_and_path_is_written_alike() {
    let mut s = fresh_session();
    s.load(&format!(
        "{N_DATA}g : N → N → N\ng = λ Prim \"Path\". (the (Path N z z) (⟨_⟩ z)) @ 0\n"
    ))
    .expect("admitted");
    let d = s.globals().lookup("g").expect("g");
    let body = s.globals().def(d).unwrap().body.term().expect("a body");
    let (printed, shown, copy) =
        shown_alike(&s, d, body, Some((text_name, text_label)), false, &[]);
    assert!(
        printed.contains("Path N z z") && !printed.contains("Prim.Path"),
        "{printed}"
    );
    let surface = layout_as(
        Syntax::Surface,
        &copy.with_numerals_written_out(),
        None,
        None,
    );
    assert!(
        surface.contains("package.Prim.Path N z z"),
        "surface: {surface}"
    );
    let mut again = fresh_session();
    again
        .load(&format!("{N_DATA}g : N → N → N\ng = {shown}\n"))
        .expect("the printed body reads back");
}

/// A `PathP` whose line does not mention its dimension is the path form `Path N z z`, which no
/// binder hides; a variable named `Path` does not turn it into an application of the prelude's
/// definition. The printed body reads back.
#[test]
fn a_pathp_with_a_constant_line_under_a_variable_named_path_is_written_alike() {
    let mut s = fresh_session();
    s.load(&format!(
        "{N_DATA}g : N → N\ng = λ \"Path\". (the (PathP (i. N) z z) (⟨_⟩ z)) @ 0\n"
    ))
    .expect("admitted");
    let d = s.globals().lookup("g").expect("g");
    let body = s.globals().def(d).unwrap().body.term().expect("a body");
    let (printed, shown, _) = shown_alike(&s, d, body, Some((text_name, text_label)), false, &[]);
    assert!(
        printed.contains("Path N z z") && !printed.contains("Prim.Path"),
        "{printed}"
    );
    let mut again = fresh_session();
    again
        .load(&format!("{N_DATA}g : N → N\ng = {shown}\n"))
        .expect("the printed body reads back");
}

/// An explicit reference to the definition `"Prim.Path"` stays a definition reference (quoted,
/// with its level argument) under a binder named `Path`, as the plain printer writes it.
#[test]
fn an_explicit_prelude_path_definition_stays_quoted() {
    let mut s = fresh_session();
    s.load(&format!(
        "{N_DATA}{PRIM_PATH}g : N → (A : Type 0) → A → A → Type 0\n\
         g = λ \"Path\" A a b. \"Prim.Path\" {{0}} A a b\n"
    ))
    .expect("admitted");
    let d = s.globals().lookup("g").expect("g");
    let body = s.globals().def(d).unwrap().body.term().expect("a body");
    let (printed, shown, _) = shown_alike(&s, d, body, Some((text_name, text_label)), false, &[]);
    assert!(printed.contains("\"Prim.Path\" {0}"), "{printed}");
    let mut again = fresh_session();
    again
        .load(&format!(
            "{N_DATA}{PRIM_PATH}g : N → (A : Type 0) → A → A → Type 0\n\
             g = {shown}\n"
        ))
        .expect("the printed body reads back");
}
