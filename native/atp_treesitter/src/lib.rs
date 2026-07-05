//! Tree-sitter NIF for grammar-accurate TypeScript/TSX signature extraction.
//!
//! The NIF never fabricates text: it parses the source and returns byte-range
//! *spans* of signature-worthy nodes. The Elixir side slices the original
//! source at those ranges, so every emitted signature is a verbatim substring
//! of the input — the same copy-only faithfulness the regex extractor has, but
//! grammar-accurate (multiline generics, arrow-function consts, overloads,
//! nested members, braces inside strings/comments are all handled correctly).
//!
//! For a node that has a body block, the returned span ends just before the
//! body's opening `{`, so the full (possibly multiline) signature is captured
//! and the body is elided. `depth` lets Elixir indent nested members; `has_body`
//! tells it to emit an elision marker.

use rustler::{Encoder, Env, NifResult, Term};
use tree_sitter::{Node, Parser};

mod atoms {
    rustler::atoms! { ok, error, parse_error }
}

/// One extracted signature span.
struct Span {
    start_byte: usize,
    end_byte: usize,
    depth: usize,
    has_body: bool,
}

impl Encoder for Span {
    fn encode<'a>(&self, env: Env<'a>) -> Term<'a> {
        // {start_byte, end_byte, depth, has_body}
        (
            self.start_byte,
            self.end_byte,
            self.depth,
            self.has_body,
        )
            .encode(env)
    }
}

/// Node kinds whose signature we keep. Containers (class/interface/enum/module)
/// are recursed into so their member signatures are kept too.
fn is_container(kind: &str) -> bool {
    matches!(
        kind,
        "class_declaration"
            | "abstract_class_declaration"
            | "interface_declaration"
            | "enum_declaration"
            | "module"
            | "internal_module"
            | "class_body"
            | "interface_body"
            | "object_type"
            | "enum_body"
    )
}

/// Leaf declarations whose signature (sans body) we keep verbatim.
fn is_keep_leaf(kind: &str) -> bool {
    matches!(
        kind,
        "function_declaration"
            | "generator_function_declaration"
            | "function_signature"
            | "method_definition"
            | "method_signature"
            | "abstract_method_signature"
            | "public_field_definition"
            | "property_signature"
            | "type_alias_declaration"
            | "import_statement"
            | "lexical_declaration" // const/let — captured whole (arrow fns etc.)
            | "variable_declaration"
            | "enum_assignment"
    )
}

/// The `{ ... }` body of a node, if any — used to end the kept span before it.
fn body_of<'a>(node: Node<'a>) -> Option<Node<'a>> {
    if let Some(b) = node.child_by_field_name("body") {
        return Some(b);
    }

    // Some grammars expose the body as a `statement_block` / `class_body`
    // child without a field name.
    let mut cursor = node.walk();
    if let Some(b) = node
        .children(&mut cursor)
        .find(|c| matches!(c.kind(), "statement_block" | "class_body" | "interface_body"))
    {
        return Some(b);
    }

    // Arrow-function const: `const f = (...) => { body }`. The body block lives
    // deep in the declarator's arrow_function value; find it so it's elided too.
    arrow_body(node)
}

/// Find a nested arrow_function's statement-block body within a declaration.
fn arrow_body<'a>(node: Node<'a>) -> Option<Node<'a>> {
    let mut cursor = node.walk();
    for child in node.children(&mut cursor) {
        if child.kind() == "arrow_function" {
            if let Some(b) = child.child_by_field_name("body") {
                if b.kind() == "statement_block" {
                    return Some(b);
                }
            }
        }
        if let Some(found) = arrow_body(child) {
            return Some(found);
        }
    }
    None
}

fn walk(node: Node, src: &[u8], depth: usize, out: &mut Vec<Span>) {
    let mut cursor = node.walk();
    for child in node.named_children(&mut cursor) {
        let kind = child.kind();

        // An export/declare wrapper contributes no declaration of its own; the
        // real declaration is an inner child. We keep the wrapper's start byte
        // (so `export`/`declare` is preserved) but compute the body from the
        // inner declaration.
        if matches!(kind, "export_statement" | "ambient_declaration") {
            match inner_declaration(child) {
                Some(inner) => emit(child.start_byte(), inner, src, depth, out),
                // e.g. `export { a, b }` / `export * from ...` — keep whole line.
                None => out.push(whole(child, depth)),
            }
            continue;
        }

        if is_container(kind) || is_keep_leaf(kind) {
            emit(child.start_byte(), child, src, depth, out);
        } else {
            // Not a declaration itself, but may contain some — recurse.
            walk(child, src, depth, out);
        }
    }
}

/// The declaration node inside an export/declare wrapper, if any.
fn inner_declaration<'a>(wrapper: Node<'a>) -> Option<Node<'a>> {
    let mut cursor = wrapper.walk();
    let found = wrapper
        .named_children(&mut cursor)
        .find(|c| is_container(c.kind()) || is_keep_leaf(c.kind()));
    found
}

/// Emit a span for `decl`, but starting at `start` (which may be an outer
/// export wrapper). If `decl` is a container, recurse into its body; if it has
/// a body block, elide it; otherwise keep it whole.
fn emit(start: usize, decl: Node, src: &[u8], depth: usize, out: &mut Vec<Span>) {
    let kind = decl.kind();

    if is_container(kind) {
        match body_of(decl) {
            Some(body) => {
                // Include the body's opening `{` in the header span so the
                // Elixir renderer can recognise a container header and close it.
                out.push(Span {
                    start_byte: start,
                    end_byte: body.start_byte() + 1,
                    depth,
                    has_body: false,
                });
                walk(body, src, depth + 1, out);
            }
            None => out.push(Span {
                start_byte: start,
                end_byte: decl.end_byte(),
                depth,
                has_body: false,
            }),
        }
    } else {
        match body_of(decl) {
            Some(body) => out.push(Span {
                start_byte: start,
                end_byte: body.start_byte(),
                depth,
                has_body: true,
            }),
            None => out.push(Span {
                start_byte: start,
                end_byte: decl.end_byte(),
                depth,
                has_body: false,
            }),
        }
    }
}

fn whole(node: Node, depth: usize) -> Span {
    Span {
        start_byte: node.start_byte(),
        end_byte: node.end_byte(),
        depth,
        has_body: false,
    }
}

/// Parse TS or TSX source and return `{:ok, [{start,end,depth,has_body}]}`.
#[rustler::nif(schedule = "DirtyCpu")]
fn extract_spans<'a>(env: Env<'a>, source: String, tsx: bool) -> NifResult<Term<'a>> {
    let language = if tsx {
        tree_sitter_typescript::LANGUAGE_TSX
    } else {
        tree_sitter_typescript::LANGUAGE_TYPESCRIPT
    };

    let mut parser = Parser::new();
    if parser.set_language(&language.into()).is_err() {
        return Ok((atoms::error(), atoms::parse_error()).encode(env));
    }

    let tree = match parser.parse(&source, None) {
        Some(t) => t,
        None => return Ok((atoms::error(), atoms::parse_error()).encode(env)),
    };

    let src = source.as_bytes();
    let mut out = Vec::new();
    walk(tree.root_node(), src, 0, &mut out);

    Ok((atoms::ok(), out).encode(env))
}

rustler::init!("Elixir.AsyncTokenPrepper.Native.TreeSitter");
