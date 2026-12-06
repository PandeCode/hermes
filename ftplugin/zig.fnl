(set vim.g.zig_fmt_parse_errors 0)
(set vim.g.zig_fmt_autosave 0)

;; flipped by hand or by zig_toggle, a second zig buffer must not
;; reset them
(when (= vim.g.zig_organise_imports nil)
  (set vim.g.zig_organise_imports false))

(when (= vim.g.zig_fix_all nil)
  (set vim.g.zig_fix_all false))

(fn find_ancestor_by [node ancestor query]
  (if (not= nil node)
      (do
        (var parent (node:parent))
        (while (and (not= nil parent) (not= (query parent) ancestor))
          (set parent (parent:parent)))
        parent)
      nil))

(fn find_ancestor_by_type [node ancestor]
  (find_ancestor_by node ancestor (fn [n] (n:type))))

;; parameters has no field name in tree-sitter-zig
(fn child_of_type [node t]
  (accumulate [found nil child (node:iter_children)]
    (or found (when (= (child:type) t) child))))

(fn text_of [node]
  (vim.treesitter.get_node_text node 0))

(fn field [node name]
  (. (node:field name) 1))

(fn current_node []
  ;; reparse first, the tree is stale right after an edit. no zig parser
  ;; gives nil here
  (let [parser (vim.treesitter.get_parser 0 :zig {:error false})]
    (when parser
      (parser:parse)
      (vim.treesitter.get_node))))

;; the cursor can be on `fn` or `pub`, where the node is the function itself
(fn current_fn []
  (let [node (current_node)
        fn_node (if (and node (= (node:type) :function_declaration)) node
                    (find_ancestor_by_type node :function_declaration))]
    (if (not fn_node) (vim.notify "not in a function" vim.log.levels.WARN)
        (not (field fn_node :body)) (vim.notify "extern function, no body"
                                                vim.log.levels.WARN)
        fn_node)))

(fn line_indent [row]
  (: (. (vim.api.nvim_buf_get_lines 0 row (+ row 1) false) 1) :match "^%s*"))

(fn replace_node [node text]
  (let [(sr sc er ec) (node:range)]
    (vim.api.nvim_buf_set_text 0 sr sc er ec (vim.split text "\n"))))

(fn insert_text [row col text]
  (vim.api.nvim_buf_set_text 0 row col row col (vim.split text "\n")))

(fn param_index [params name]
  (var found nil)
  (for [i 0 (- (params:named_child_count) 1) &until found]
    (let [p (params:named_child i)]
      (when (and (= (p:type) :parameter) (= (text_of (field p :name)) name))
        (set found i))))
  found)

;; the range that takes an item and one comma next to it out of a list
(fn list_item_range [node]
  (let [nxt (node:next_named_sibling)
        prev (node:prev_named_sibling)
        (sr sc er ec) (node:range)]
    (if nxt (let [(nr nc) (nxt:start)] [sr sc nr nc])
        prev (let [(pr pc) (prev:end_)] [pr pc er ec])
        [sr sc er ec])))

;; fn func() void {
; // if i im here
; }
; ->
; fn func(gpa: std.mem.Allocator) void {
;   _ = gpa;
; // if i im here
; }
;
; the discard keeps the new param compiling until it is used, then zig asks
; for it to go
(fn uses [node name]
  (accumulate [found false child (node:iter_children)]
    (or found (and (= (child:type) :identifier) (= (text_of child) name))
        (uses child name))))

(fn has_self [params]
  (let [first (params:named_child 0)]
    (and first (= (text_of (field first :name)) :self) first)))

;; the call around a reference to the function: f(..) or x.f(..)
(fn call_of [ref]
  (let [parent (and ref (ref:parent))
        callee (if (and parent (= (parent:type) :field_expression)) parent ref)
        call (and callee (callee:parent))]
    (when (and call (= (call:type) :call_expression)
               (= (. (call:field :function) 1) callee))
      (values call (not= callee ref)))))

;; runs `edit` on every call to the function zls knows of, in every file.
;; edit gets the call and whether it was obj.f(..), and returns the range to
;; replace and the text for it, or nil
(fn edit_callers [fn_node edit what]
  (let [name_node (field fn_node :name)
        (row col) (name_node:start)
        edits {}]
    (each [_ client (ipairs (vim.lsp.get_clients {:bufnr 0 :name :zls}))]
      (let [enc client.offset_encoding
            line (. (vim.api.nvim_buf_get_lines 0 row (+ row 1) false) 1)
            req {:textDocument (vim.lsp.util.make_text_document_params 0)
                 :position {:line row
                            :character (vim.str_utfindex line enc col false)}
                 :context {:includeDeclaration false}}
            uri (vim.uri_from_bufnr 0)
            ask #(let [res (client:request_sync :textDocument/references req
                                                2000 0)]
                   (or (and res res.result) []))
            first (ask)
            ;; zls only looks in other files once it knows which build the
            ;; file is in, and the first request is what makes it find out
            refs (if (and (vim.startswith (text_of fn_node) "pub ")
                          (: (vim.iter first) :all #(= $.uri uri)))
                     (do
                       (vim.wait 300)
                       (ask))
                     first)]
        (each [_ loc (ipairs refs)]
          (let [buf (vim.uri_to_bufnr loc.uri)
                _ (vim.fn.bufload buf)
                parser (vim.treesitter.get_parser buf :zig {:error false})
                r loc.range.start.line
                text (. (vim.api.nvim_buf_get_lines buf r (+ r 1) false) 1)
                c (vim.str_byteindex text enc loc.range.start.character false)]
            (when parser
              (parser:parse)
              (let [ref (parser:named_node_for_range [r c r c])
                    (call member?) (call_of ref)
                    change (and call (edit call member?))]
                (when change
                  (when (not (. edits buf)) (tset edits buf []))
                  (table.insert (. edits buf) change))))))))
    ;; from the end of each buffer, so earlier positions still hold
    (var calls 0)
    (each [buf list (pairs edits)]
      (table.sort list
                  (fn [a b]
                    (or (> (. a 1) (. b 1))
                        (and (= (. a 1) (. b 1)) (> (. a 2) (. b 2))))))
      (each [_ [sr sc er ec text] (ipairs list)]
        (set calls (+ calls 1))
        (vim.api.nvim_buf_set_text buf sr sc er ec (vim.split text "\n"))))
    (when (> calls 0)
      (vim.notify (.. what " " calls " call" (if (= calls 1) "" :s))))
    [row col]))

;; puts `name` in a call so it still compiles. in a method obj.f(..) gets it
;; first, T.f(obj, ..) after obj
(fn add_arg [name self? count]
  (fn [call member?]
    (let [args (field call :arguments)
          n (args:named_child_count)
          after_self (and self? member? (= n count) (> n 0))
          (er ec) (if after_self (: (args:named_child 0) :end_)
                      (let [(ar ac) (args:start)]
                        (values ar (+ ac 1))))]
      [er
       ec
       er
       ec
       (if after_self (.. ", " name)
           (= n 0) name
           (.. name ", "))])))

;; takes the argument for parameter `index` out of a call. obj.f(..) has no
;; argument for self, so one less
(fn remove_arg [index self? count]
  (fn [call member?]
    (let [args (field call :arguments)
          n (args:named_child_count)
          i (if (and self? member? (< n count)) (- index 1) index)
          arg (and (>= i 0) (< i n) (args:named_child i))]
      (when arg
        (let [[sr sc er ec] (list_item_range arg)]
          [sr sc er ec ""])))))

;; the function again after edits, by the position of its name, which no
;; call edit moves
(fn refind_fn [row col]
  (let [parser (vim.treesitter.get_parser 0 :zig)]
    (parser:parse)
    (find_ancestor_by_type (parser:named_node_for_range [row col row col])
                           :function_declaration)))

(fn add_param [found name type]
  (let [params (child_of_type found :parameters)
        [row col] (edit_callers found
                                (add_arg name (has_self params)
                                         (params:named_child_count))
                                (.. "added " name " to"))
        fn_node (refind_fn row col)
        params (child_of_type fn_node :parameters)
        body (field fn_node :body)
        (_ _ end_row) (body:range)
        (brow bcol) (body:start)
        (prow pcol) (params:start)
        indent (line_indent (fn_node:start))
        one_line (= brow end_row)
        param (.. name ": " type)]
    ;; the body comes after the params, edit it first so the params
    ;; position still holds. a recursive call already uses the name,
    ;; and zig rejects a discard of a used parameter
    (when (not (uses body name))
      (insert_text brow (+ bcol 1)
                   (.. "\n" indent "    _ = " name ";"
                       (if one_line (.. "\n" indent) ""))))
    ;; after self in methods, so obj.method() calls stay valid
    (let [first (has_self params)]
      (if first
          (let [(srow scol) (first:end_)]
            (insert_text srow scol (.. ", " param)))
          (insert_text prow (+ pcol 1)
                       (if (= 0 (params:named_child_count)) param
                           (.. param ", ")))))))

;; the other way: out of the calls, the discard add_param put in, and the
;; parameter list
(fn remove_param [found name index]
  (let [params (child_of_type found :parameters)
        [row col] (edit_callers found
                                (remove_arg index (has_self params)
                                            (params:named_child_count))
                                (.. "took " name " out of"))
        fn_node (refind_fn row col)
        body (field fn_node :body)
        (brow _) (body:start)
        (_ _ erow) (body:range)]
    ;; from the bottom, so the rows above, the params among them, still hold
    (for [r erow brow -1]
      (when (: (. (vim.api.nvim_buf_get_lines 0 r (+ r 1) false) 1) :match
               (.. "^%s*_ = " name ";%s*$"))
        (vim.api.nvim_buf_set_lines 0 r (+ r 1) false [])))
    (let [[sr sc er ec] (list_item_range (: (child_of_type fn_node :parameters)
                                            :named_child index))]
      (vim.api.nvim_buf_set_text 0 sr sc er ec [""]))
    ;; a body that was {} before add_param split it goes back to {}
    (let [body (field (refind_fn row col) :body)]
      (when (: (text_of body) :match "^{%s*}$")
        (replace_node body "{}"))
      (when (uses body name)
        (vim.notify (.. name " is still used in the function")
                    vim.log.levels.WARN)))))

(fn zig_toggle_param [name type]
  (let [found (current_fn)
        params (and found (child_of_type found :parameters))
        index (and params (param_index params name))]
    (if (not params) nil
        index (remove_param found name index)
        (add_param found name type))))

;; zig error set generation
; fn f() !void {
;     // when i am within the tscontext of is function
;     return error.hello;
; }
;
; // generate
;
; const f_errors = error{ hello };
; fn f() f_errors!void {
;     return error.hello;
; }
;
; running it again adds new errors to f_errors and keeps the ones there, so
; errors that only come in through try can be added by hand
(fn returned_errors [body]
  (let [names []]
    (fn walk [node in_return]
      (each [child (node:iter_children)]
        (case (child:type)
          :function_declaration nil
          (where :error_type in_return)
          (table.insert names (text_of (child:named_child 0)))
          t (walk child (or in_return (= t :return_expression))))))

    (walk body false)
    names))

(fn set_members [set_node]
  (icollect [child (set_node:iter_children)]
    (when (= (child:type) :identifier) (text_of child))))

(fn merge [existing found]
  (let [seen (collect [_ n (ipairs existing)] n true)
        out (icollect [_ n (ipairs existing)] n)]
    (each [_ n (ipairs found)]
      (when (not (. seen n))
        (tset seen n true)
        (table.insert out n)))
    out))

;; the error set declaration named `name` next to the function
(fn find_set_decl [fn_node name]
  (accumulate [found nil child (: (fn_node:parent) :iter_children)]
    (or found (when (and (= (child:type) :variable_declaration)
                         (= (text_of (child:named_child 0)) name)
                         (= (: (child:named_child 1) :type)
                            :error_set_declaration))
                (child:named_child 1)))))

;; above the function and its /// doc comment
(fn insert_set_decl [fn_node decl]
  (var row (fn_node:start))
  (while (and (> row 0) (: (. (vim.api.nvim_buf_get_lines 0 (- row 1) row false)
                              1) :match "^%s*///"))
    (set row (- row 1)))
  (vim.api.nvim_buf_set_lines 0 row row false
                              [(.. (line_indent (fn_node:start)) decl)]))

(fn zig_gen_errs []
  (let [fn_node (current_fn)]
    (when fn_node
      (let [name (.. (text_of (field fn_node :name)) :_errors)
            ret (field fn_node :type)
            err (and (= (ret:type) :error_union_type) (field ret :error))
            decl_set (find_set_decl fn_node name)
            inline_set (and err (= (err:type) :error_set_declaration) err)
            found (returned_errors (field fn_node :body))
            members (merge (if decl_set (set_members decl_set)
                               inline_set (set_members inline_set)
                               []) found)
            ;; zig fmt style, error{a} and error{ a, b }
            set_text (if (= 1 (length members))
                         (.. "error{" (. members 1) "}")
                         (.. "error{ " (table.concat members ", ") " }"))
            pub (if (vim.startswith (text_of fn_node) "pub ") "pub " "")]
        (if (= 0 (length members))
            (vim.notify "no return error.X in this function")
            (and err (not inline_set) (not= (text_of err) name))
            (vim.notify (.. "returns " (text_of err) ", left alone"))
            (do
              ;; the return type comes after where the declaration goes, so
              ;; change it first
              (if (not err)
                  (replace_node ret
                                (.. name "!"
                                    (if (= (ret:type) :error_union_type)
                                        (text_of (field ret :ok))
                                        (text_of ret))))
                  inline_set
                  (replace_node inline_set name))
              (if decl_set
                  (replace_node decl_set set_text)
                  (insert_set_decl fn_node
                                   (.. pub "const " name " = " set_text ";")))))))))

;; the generated `f_errors!T` and its `const f_errors = error{..};`, nil
;; for any other return type
(fn generated_set [fn_node]
  (let [name (.. (text_of (field fn_node :name)) :_errors)
        ret (field fn_node :type)
        err (and (= (ret:type) :error_union_type) (field ret :error))
        errset (and err (= (text_of err) name) (find_set_decl fn_node name))]
    (when errset
      (values errset ret))))

;; back to an inferred `!T`, the set goes
(fn zig_remove_errs []
  (let [fn_node (current_fn)]
    (when fn_node
      (let [(errset ret) (generated_set fn_node)]
        (if (not errset)
            (vim.notify "no generated error set on this function")
            (let [(sr _ er _) (: (errset:parent) :range)]
              ;; the return type is below the set, change it first
              (replace_node ret (.. "!" (text_of (field ret :ok))))
              (vim.api.nvim_buf_set_lines 0 sr (+ er 1) false [])))))))

;; the call under the cursor, f(..) or x.f(..). on `try` it is the one after
(fn call_at [node]
  (if (not node) nil
      (and (= (node:type) :try_expression)
           (= (: (node:named_child 0) :type) :call_expression)) (node:named_child 0)
      (= (node:type) :call_expression) node
      (find_ancestor_by_type node :call_expression)))

(fn tried? [call]
  (let [parent (call:parent)]
    (and parent (= (parent:type) :try_expression) parent)))

(fn zig_toggle_try []
  (let [call (call_at (current_node))
        try (and call (tried? call))]
    (if (not call) (vim.notify "not in a call") try
        (let [(tr tc) (try:start)
              (cr cc) (call:start)]
          (vim.api.nvim_buf_set_text 0 tr tc cr cc [""]))
        (let [(cr cc) (call:start)]
          (insert_text cr cc "try ")))))

(fn zig_toggle [flag label]
  (tset vim.g flag (not (. vim.g flag)))
  (vim.notify (.. label " on save: " (if (. vim.g flag) :on :off))))

;; format and jsonStringify for the struct, union or enum the cursor is in
; const Token = union(enum) {
;     LP: void,
;     NU: f32,
; };
;
; // generate
;
; const Token = union(enum) {
;     LP: void,
;     NU: f32,
;
;     pub fn format(self: @This(), w: *std.Io.Writer) std.Io.Writer.Error!void {
;         switch (self) {
;             .LP => try w.writeAll("LP"),
;             .NU => |v| try w.print("NU({d})", .{v}),
;         }
;     }
; };
;
; running it again rewrites the method from the fields as they are now
(local containers {:struct_declaration :struct
                   :union_declaration :union
                   :enum_declaration :enum})

(fn container_at [node]
  (if (not node) nil
      (. containers (node:type)) node
      (= (node:type) :variable_declaration) (let [value (node:named_child 1)]
                                              (if (and value
                                                       (. containers
                                                          (value:type)))
                                                  value
                                                  (container_at (node:parent))))
      (container_at (node:parent))))

;; `const Name = struct {..}` gives Name, a struct returned from a function
;; has none
(fn container_name [node]
  (let [parent (node:parent)]
    (when (= (parent:type) :variable_declaration)
      (text_of (parent:named_child 0)))))

;; the value of the declaration a type names, by its last part, so
;; Machine.Value finds `const Value = union {..}` inside Machine
(fn decl_value [type]
  (let [name (or (type:match "([%w_]+)$") type)
        tree (. (: (vim.treesitter.get_parser 0 :zig) :parse) 1)
        query (vim.treesitter.query.parse :zig
                                          "(variable_declaration (identifier) @name)")]
    (accumulate [found nil _ decl (query:iter_captures (tree:root) 0)]
      (or found (when (= (text_of decl) name)
                  (: (decl:parent) :named_child 1))))))

;; `Stack` with const Stack = Array(Value) and const Array = std.ArrayList
;; reads as std.ArrayList(Value). function types are left as they are
(fn resolve [type]
  (fn alias [name]
    ;; types are TitleCase, a lowercase name is more likely a local
    (let [value (and (: (name:match "[%w_]+$") :match "^%u") (decl_value name))]
      (when (and value
                 (or (= (value:type) :identifier)
                     (= (value:type) :field_expression)
                     (= (value:type) :call_expression)))
        (text_of value))))

  (var out type)
  (for [_ 1 4 &until (out:find "fn%s*%(")]
    (set out (out:gsub "[%a_][%w_%.]*" alias)))
  out)

(fn container_fields [node]
  (icollect [child (node:iter_children)]
    (let [name (field child :name)
          type (field child :type)]
      ;; `_` makes an enum non-exhaustive, it is no field. `struct {}` parses
      ;; as one field with a missing name
      (when (and (= (child:type) :container_field) (not (child:has_error))
                 (not= (text_of name) "_"))
        {:name (text_of name) :type (and type (resolve (text_of type)))}))))

(fn container_method [node name]
  (accumulate [found nil child (node:iter_children)]
    (or found (when (and (= (child:type) :function_declaration)
                         (= (text_of (field child :name)) name))
                child))))

;; a type in this file that already has a format method takes {f}, zig
;; refuses {} on it
(fn formats? [type self_name]
  (or (= type self_name)
      (let [value (decl_value type)]
        (and value (. containers (value:type)) (container_method value :format)
             true))))

(fn enum? [type]
  (let [value (decl_value type)]
    (and value (= (value:type) :enum_declaration))))

(fn error_set? [type]
  (or (= type :anyerror) (vim.startswith type "error{")
      (let [value (decl_value type)]
        (and value (= (value:type) :error_set_declaration)))))

;; the placeholder for a field of `type`, without the braces
(fn spec [type self_name]
  (if (type:match "^%?")
      (let [inner (spec (type:sub 2) self_name)]
        (if (= inner :any) :any (.. "?" inner)))
      (or (type:match "^%[.-%]%s*const%s+u8$") (type:match "^%[.-%]u8$"))
      :s
      (or (type:match "^[iuf]%d+$") (type:match "^[iu]size$")
          (type:match "^comptime_") (type:match "^c_"))
      :d
      (error_set? type)
      :t
      (formats? type self_name)
      :f
      (enum? type)
      :t
      :any))

;; the text between the outer parens of `Name(a, b(c, d))`, split at the
;; commas that are not inside other brackets
(fn type_args [type]
  (let [inner (or (type:match "%((.*)%)$") "")
        args []]
    (var depth 0)
    (var start 1)
    (for [i 1 (length inner)]
      (let [c (inner:sub i i)]
        (if (c:match "[%(%[{]") (set depth (+ depth 1))
            (c:match "[%)%]}]") (set depth (- depth 1))
            (and (= c ",") (= depth 0)) (do
                                          (table.insert args
                                                        (vim.trim (inner:sub start
                                                                             (- i
                                                                                1))))
                                          (set start (+ i 1))))))
    (table.insert args (vim.trim (inner:sub start)))
    args))

(fn pointee [type]
  (or (type:match "^%*const%s+(.+)$") (type:match "^%*(.+)$")))

;; std lists and maps, or a slice or array of anything but u8, which prints
;; as a string
(fn collection [type]
  (let [bare (or (pointee type) type)
        name (bare:match "^([%w_%.]+)%(")
        args (type_args bare)]
    (if (not name)
        (let [(inner elem) (bare:match "^%[([^%]]*)%]%s*(.+)$")
              elem (and elem (elem:gsub "^const%s+" ""))]
          (when (and elem (not (inner:find "*" 1 true)) (not= elem :u8))
            {:kind :slice : elem}))
        (or (name:match "ArrayList%w*$") (name:match "array_list%.%w+$"))
        {:kind :list :elem (. args 1)}
        (name:match "String%w*HashMap%w*$")
        {:kind :map :key "[]const u8" :value (. args 1)}
        (or (name:match "HashMap%w*$") (name:match "hash_map%.%w+$"))
        {:kind :map :key (. args 1) :value (. args 2)})))

;; *T prints and writes as T, lists and maps keep the pointer, .items and
;; .iterator() go through it
(fn deref [expr type]
  (let [to (pointee type)]
    (if (and to (not= to :anyopaque) (not (collection type)))
        (deref (.. expr ".*") to)
        (values expr type))))

(fn optional_collection [type]
  (and (type:match "^%?") (collection (type:sub 2)) (type:sub 2)))

(fn indent_lines [lines]
  (icollect [_ line (ipairs lines)] (.. "    " line)))

;; ?T of a list or map unwraps into `some`, null prints null
(fn unwrap [expr inner value_lines null_line]
  (doto [(.. "if (" expr ") |some| {")]
    (vim.list_extend (indent_lines (value_lines :some inner)))
    (table.insert (.. "} else " null_line))))

;; statements that print the value of `expr`, [a, b] for lists and slices
;; and { k: v } for maps. elements take a placeholder, lists of lists are
;; left to {any}
(fn format_value [expr type self_name]
  (let [(expr type) (deref expr type)
        inner (optional_collection type)]
    (case (collection type)
      {:kind :map : key : value} (let [(k ktype) (deref "e.key_ptr.*" key)
                                       (v vtype) (deref "e.value_ptr.*" value)]
                                   ["try w.writeAll(\"{ \");"
                                    "{"
                                    (.. "    var it = " expr ".iterator();")
                                    "    var i: usize = 0;"
                                    "    while (it.next()) |e| : (i += 1) {"
                                    "        if (i != 0) try w.writeAll(\", \");"
                                    (.. "        try w.print(\"{"
                                        (spec ktype self_name) "}: {"
                                        (spec vtype self_name) "}\", .{ " k ", "
                                        v " });")
                                    "    }"
                                    "}"
                                    "try w.writeAll(\" }\");"])
      {:kind :list :elem :u8} [(.. "try w.print(\"{s}\", .{" expr ".items});")]
      {: kind : elem} (let [(item itype) (deref :item elem)]
                        ["try w.writeAll(\"[\");"
                         (.. "for (" expr (if (= kind :list) ".items" "")
                             ", 0..) |item, i| {")
                         "    if (i != 0) try w.writeAll(\", \");"
                         (.. "    try w.print(\"{" (spec itype self_name)
                             "}\", .{" item "});")
                         "}"
                         "try w.writeAll(\"]\");"])
      _ (if inner
            (unwrap expr inner #(format_value $1 $2 self_name)
                    "try w.writeAll(\"null\");")
            [(.. "try w.print(\"{" (spec type self_name) "}\", .{" expr "});")]))))

(fn json_value [expr type]
  (let [(expr type) (deref expr type)
        inner (optional_collection type)]
    (case (collection type)
      {:kind :map : key} (if (= (spec key) :s)
                             ["{"
                              "    try jws.beginObject();"
                              (.. "    var it = " expr ".iterator();")
                              "    while (it.next()) |e| {"
                              "        try jws.objectField(e.key_ptr.*);"
                              "        try jws.write(e.value_ptr.*);"
                              "    }"
                              "    try jws.endObject();"
                              "}"]
                             ["{"
                              "    try jws.beginArray();"
                              (.. "    var it = " expr ".iterator();")
                              "    while (it.next()) |e| {"
                              "        try jws.beginArray();"
                              "        try jws.write(e.key_ptr.*);"
                              "        try jws.write(e.value_ptr.*);"
                              "        try jws.endArray();"
                              "    }"
                              "    try jws.endArray();"
                              "}"])
      {:kind :list} [(.. "try jws.write(" expr ".items);")]
      _ (if inner
            (unwrap expr inner json_value "try jws.write(null);")
            [(.. "try jws.write(" expr ");")]))))

;; text before and after a value goes into the writeAll it starts or ends
;; with, when it has one
(fn wrap_value [before lines after]
  (let [out (vim.list_slice lines)
        write #(.. "try w.writeAll(\"" $1 "\");")
        written #($1:match "^try w%.writeAll%(\"(.*)\"%);$")
        first (written (. out 1))
        last (written (. out (length out)))]
    (if first (tset out 1 (write (.. before first)))
        (table.insert out 1 (write before)))
    (when (not= after "")
      (if last (tset out (length out) (write (.. last after)))
          (table.insert out (write after))))
    out))

;; a field that takes more than one print statement
(fn complex? [type]
  (let [(_ type) (deref "" type)]
    (or (collection type) (optional_collection type))))

(fn nonexhaustive? [node]
  (accumulate [found false child (node:iter_children)]
    (or found (and (= (child:type) :container_field)
                   (= (text_of (field child :name)) "_")))))

;; allocators and io print as their vtable and have no json, function
;; pointers neither. a struct leaves them out, a union prints the tag
(fn hidden? [type]
  (or (= type :std.mem.Allocator) (= type :std.Io) (= type :std.Random)
      (type:find "fn%s*%(")))

(fn no_value? [f]
  (or (not f.type) (= f.type :void) (hidden? f.type)))

;; writeAll("a"); writeAll("b") is writeAll("ab"), and a writeAll next to a
;; one line print goes into its format string
(fn merge_writes [lines]
  (let [out []
        escape #(pick-values 1 (-> $1 (: :gsub "{" "{{") (: :gsub "}" "}}")))]
    (each [_ line (ipairs lines)]
      (let [prev (. out (length out))
            (pi pw) (if prev (prev:match "^(%s*)try w%.writeAll%(\"(.*)\"%);$"))
            (li lw) (line:match "^(%s*)try w%.writeAll%(\"(.*)\"%);$")
            (pp pf pa) (if prev
                           (prev:match "^(%s*)try w%.print%(\"(.*)\", (%.{.*})%);$"))
            (lp lf la) (line:match "^(%s*)try w%.print%(\"(.*)\", (%.{.*})%);$")]
        (if (and pw lw (= pi li))
            (tset out (length out) (.. li "try w.writeAll(\"" pw lw "\");"))
            (and pw lf (= pi lp))
            (tset out (length out)
                  (.. lp "try w.print(\"" (escape pw) lf "\", " la ");"))
            (and pf lw (= pp li))
            (tset out (length out)
                  (.. li "try w.print(\"" pf (escape lw) "\", " pa ");"))
            (table.insert out line))))
    out))

;; one print with every field when they all take a placeholder, otherwise
;; a print or a loop per field
(fn format_struct [name fields]
  (let [shown (icollect [_ f (ipairs fields)]
                (when (not (no_value? f)) f))
        any_complex (accumulate [any false _ f (ipairs shown)]
                      (or any (complex? f.type)))
        exprs (icollect [_ f (ipairs shown)]
                [(deref (.. :self. f.name) f.type)])
        parts (icollect [i f (ipairs shown)]
                (.. "." f.name " = {" (spec (. exprs i 2) name) "}"))
        args (icollect [_ [expr] (ipairs exprs)] expr)
        text (.. (or name "") "{{ " (table.concat parts ", ") " }}")]
    (if (= 0 (length shown)) [(.. "try w.writeAll(\"" (or name "") "{}\");")]
        any_complex (let [lines [(.. "try w.writeAll(\"" (or name "") "{ \");")]]
                     (each [i f (ipairs shown)]
                       (let [label (.. (if (= i 1) "" ", ") "." f.name " = ")]
                         (if (complex? f.type)
                             (vim.list_extend lines
                                              (wrap_value label
                                                          (format_value (.. :self.
                                                                            f.name)
                                                                        f.type
                                                                        name)
                                                          ""))
                             (table.insert lines
                                           (.. "try w.print(\"" label "{"
                                               (spec (. exprs i 2) name)
                                               "}\", .{" (. args i) "});")))))
                     (table.insert lines "try w.writeAll(\" }\");")
                     lines)
        ;; zig fmt keeps a trailing comma list one per line
        (> (length args) 3) (let [lines [(.. "try w.print(\"" text "\", .{")]]
                             (each [_ a (ipairs args)]
                               (table.insert lines (.. "    " a ",")))
                             (table.insert lines "});")
                             lines)
        [(.. "try w.print(\"" text "\", .{ " (table.concat args ", ") " });")])))

(fn format_union [name fields]
  (let [lines ["switch (self) {"]]
    (each [_ f (ipairs fields)]
      (if (no_value? f)
          (table.insert lines (.. "    ." f.name " => try w.writeAll(\"" f.name
                                  "\"),"))
          (complex? f.type)
          (do
            (table.insert lines (.. "    ." f.name " => |v| {"))
            (vim.list_extend lines
                             (indent_lines (indent_lines (wrap_value (.. f.name
                                                                         "(")
                                                                     (format_value :v
                                                                                   f.type
                                                                                   name)
                                                                     ")"))))
            (table.insert lines "    },"))
          (let [(expr type) (deref :v f.type)]
            (table.insert lines (.. "    ." f.name " => |v| try w.print(\""
                                    f.name "({" (spec type name) "})\", .{" expr
                                    "}),")))))
    (table.insert lines "}")
    lines))

(fn format_body [kind node name fields]
  (case kind
    :enum (if (nonexhaustive? node)
              ["if (std.enums.tagName(@This(), self)) |tag| {"
               "    try w.writeAll(tag);"
               "} else {"
               "    try w.print(\"{d}\", .{@backingInt(self)});"
               "}"]
              ["try w.writeAll(@tagName(self));"])
    :union (merge_writes (format_union name fields))
    :struct (merge_writes (format_struct name fields))))

;; void tags are their name, the rest {"tag": payload}, structs an object of
;; their fields. lists write their items, maps with string keys an object
;; and other maps [[key, value], ..]
(fn json_body [kind node _ fields]
  (case kind
    :enum (if (nonexhaustive? node)
              ["if (std.enums.tagName(@This(), self)) |tag| {"
               "    try jws.write(tag);"
               "} else {"
               "    try jws.write(@backingInt(self));"
               "}"]
              ["try jws.write(@tagName(self));"])
    :union (let [lines ["switch (self) {"]]
             (each [_ f (ipairs fields)]
               (if (no_value? f)
                   (table.insert lines
                                 (.. "    ." f.name " => try jws.write(\""
                                     f.name "\"),"))
                   (do
                     (table.insert lines (.. "    ." f.name " => |v| {"))
                     (table.insert lines "        try jws.beginObject();")
                     (table.insert lines
                                   (.. "        try jws.objectField(\"" f.name
                                       "\");"))
                     (vim.list_extend lines
                                      (indent_lines (indent_lines (json_value :v
                                                                              f.type))))
                     (table.insert lines "        try jws.endObject();")
                     (table.insert lines "    },"))))
             (table.insert lines "}")
             lines)
    :struct (let [lines ["try jws.beginObject();"]]
              (each [_ f (ipairs fields)]
                (when (not (no_value? f))
                  (table.insert lines
                                (.. "try jws.objectField(\"" f.name "\");"))
                  (vim.list_extend lines (json_value (.. :self. f.name) f.type))))
              (table.insert lines "try jws.endObject();")
              lines)))

;; a struct with no fields never reads self, and zig wants unused params gone
(fn method_lines [signature body uses_self indent]
  (let [lines [(.. indent "pub fn "
                   (if uses_self signature (signature:gsub "self: " "_: " 1))
                   " {")]]
    (each [_ line (ipairs body)]
      (table.insert lines (.. indent "    " line)))
    (table.insert lines (.. indent "}"))
    lines))

;; after the last field or decl, so comments at the end stay above it. a
;; field without a trailing comma gets one
(fn insert_method [node lines]
  (let [children (icollect [child (node:iter_children)]
                   (when (not (child:has_error)) child))
        close (. children (length children))
        last (. children (- (length children) 1))
        code (icollect [_ c (ipairs children)]
               (when (not= (c:type) :comment) c))
        last_code (. code (- (length code) 1))
        (er ec) (last:end_)
        (cr cc) (close:start)
        indent (line_indent (node:start))
        text (.. (if (= (last:type) "{") "\n" "\n\n") (table.concat lines "\n")
                 "\n" indent)]
    ;; only space is between them, replacing it puts } on a line of its own
    (vim.api.nvim_buf_set_text 0 er ec cr cc (vim.split text "\n"))
    (when (= (last_code:type) :container_field)
      (let [(fr fc) (last_code:end_)]
        (insert_text fr fc ",")))))

(local methods {:format {:signature "format(self: @This(), w: *std.Io.Writer) std.Io.Writer.Error!void"
                         :body format_body}
                :jsonStringify {:signature "jsonStringify(self: @This(), jws: anytype) !void"
                                :body json_body}})

;; union(enum) and union(Tag) have a tag, the ( comes before the {
(fn untagged? [kind node]
  (and (= kind :union) (not (: (text_of node) :match "^[^{]*%("))))

;; struct { u8, bool } has types and no names
(fn tuple? [kind fields]
  (and (= kind :struct) (accumulate [any false _ f (ipairs fields)]
                          (or any (not f.type)))))

(fn generates? [node]
  (let [kind (. containers (node:type))]
    (not (or (untagged? kind node) (tuple? kind (container_fields node))))))

(fn gen_method [node method]
  (let [kind (. containers (node:type))
        fields (container_fields node)
        uses_self (or (not= kind :struct)
                      (accumulate [any false _ f (ipairs fields)]
                        (or any (not (no_value? f)))))
        {: signature : body} (. methods method)
        existing (container_method node method)
        indent (.. (line_indent (node:start)) "    ")
        lines (method_lines signature
                            (body kind node (container_name node) fields)
                            uses_self indent)]
    (if existing
        (let [(sr sc er ec) (existing:range)]
          ;; the first line keeps the indent already in front of the node
          (tset lines 1 (: (. lines 1) :sub (+ (length indent) 1)))
          (vim.api.nvim_buf_set_text 0 sr sc er ec lines))
        (insert_method node lines))))

(fn zig_gen_method [method]
  (let [node (container_at (current_node))
        kind (and node (. containers (node:type)))]
    (if (not node) (vim.notify "not in a struct, union or enum"
                               vim.log.levels.WARN)
        (untagged? kind node)
        (vim.notify "untagged union, nothing to switch on" vim.log.levels.WARN)
        (tuple? kind (container_fields node))
        (vim.notify "tuple struct, its fields have no names"
                    vim.log.levels.WARN) (gen_method node method))))

;; the types of this file a type's fields hold, through lists, maps and
;; aliases
(fn used_types [node]
  (let [found []]
    (each [_ f (ipairs (container_fields node))]
      (when (not (no_value? f))
        (each [name (f.type:gmatch "[%a_][%w_%.]*")]
          (let [value (decl_value name)]
            (when (and value (. containers (value:type)))
              (table.insert found value))))))
    found))

;; the type and every type it holds that has no `method` yet, innermost
;; first, so each outer method finds the {f} of the ones inside
(fn cascade [node method]
  (let [order []
        seen {}]
    (fn visit [n]
      (when (not (. seen (n:id)))
        (tset seen (n:id) true)
        (each [_ t (ipairs (used_types n))]
          (visit t))
        (when (or (= n node)
                  (and (generates? n) (not (container_method n method))))
          (table.insert order n))))

    (visit node)
    order))

(local cascade_ns (vim.api.nvim_create_namespace :zig_cascade))

;; each edit moves the types after it, an extmark at each start follows
(fn zig_cascade_method [method]
  (let [node (container_at (current_node))
        marks (icollect [_ n (ipairs (cascade node method))]
                (let [(row col) (n:start)]
                  (vim.api.nvim_buf_set_extmark 0 cascade_ns row col {})))]
    (each [_ mark (ipairs marks)]
      (let [[row col] (vim.api.nvim_buf_get_extmark_by_id 0 cascade_ns mark {})
            parser (vim.treesitter.get_parser 0 :zig)]
        (parser:parse)
        (gen_method (container_at (parser:named_node_for_range [row
                                                                col
                                                                row
                                                                col]))
                    method)))
    (vim.api.nvim_buf_clear_namespace 0 cascade_ns 0 -1)
    (vim.notify (.. method " on " (length marks) " type"
                    (if (= 1 (length marks)) "" :s)))))

(local null_ls (require :null-ls))

;; the function actions only show up with the cursor in a function, and
;; each says what it does there: Add_Io or Remove_Io and so on
(fn node_at [params]
  (let [parser (vim.treesitter.get_parser params.bufnr :zig {:error false})
        (r c) (values (- params.row 1) params.col)]
    (when parser
      (parser:parse)
      (parser:named_node_for_range [r c r c]))))

(fn fn_at [node]
  (if (and node (= (node:type) :function_declaration)) node
      (find_ancestor_by_type node :function_declaration)))

(local param_actions [[:Io :io :std.Io]
                      [:Allocator :gpa :std.mem.Allocator]
                      [:Ctx :ctx :Context]])

(fn fn_actions [fn_node node]
  (let [params (child_of_type fn_node :parameters)
        call (call_at node)
        actions (if (generated_set fn_node)
                    [{:title :Update_Errors :action zig_gen_errs}
                     {:title :Remove_Errors :action zig_remove_errs}]
                    [{:title :Add_Errors :action zig_gen_errs}])]
    (when call
      (table.insert actions
                    {:title (if (tried? call) :Remove_Try :Add_Try)
                     :action zig_toggle_try}))
    (each [_ [label name type] (ipairs param_actions)]
      (table.insert actions
                    {:title (.. (if (param_index params name) :Remove_ :Add_)
                                label)
                     :action #(zig_toggle_param name type)}))
    actions))

;; Cascade_ shows up when types inside have no method yet
(fn method_actions [container]
  (let [actions []]
    (each [_ [method label] (ipairs [[:format :Format]
                                     [:jsonStringify :JsonStringify]])]
      (table.insert actions
                    {:title (.. (if (container_method container method)
                                    :Update_
                                    :Make_)
                                label)
                     :action #(zig_gen_method method)})
      (when (> (length (cascade container method)) 1)
        (table.insert actions
                      {:title (.. :Cascade_ label)
                       :action #(zig_cascade_method method)})))
    actions))

(fn zig_actions [params]
  (let [node (node_at params)
        fn_node (fn_at node)
        container (container_at node)
        toggles [{:title (.. :Toggle_FixAll
                             (if vim.g.zig_fix_all ": On" ": Off"))
                  :action #(zig_toggle :zig_fix_all "fix all")}
                 {:title (.. :Toggle_OrganiseImports
                             (if vim.g.zig_organise_imports ": On" ": Off"))
                  :action #(zig_toggle :zig_organise_imports "organise imports")}]]
    (let [actions (if (and fn_node (field fn_node :body))
                      (fn_actions fn_node node)
                      [])]
      (when (and container (generates? container))
        (vim.list_extend actions (method_actions container)))
      (vim.list_extend actions toggles))))

;; this file runs for every zig buffer, the source is global
(when (not (null_ls.is_registered :zig-actions_no_show))
  (null_ls.register {:name :zig-actions_no_show
                     :method [null_ls.methods.CODE_ACTION]
                     :filetypes [:zig]
                     :generator {:fn zig_actions}}))

(local group (vim.api.nvim_create_augroup :zig_on_save {:clear false}))
(vim.api.nvim_clear_autocmds {: group :buffer 0})

;; vim.lsp.buf.code_action is async, its edits land after the write and leave
;; the buffer modified, so ask zls and apply the edits before writing
(fn apply_source_action [buf kind]
  (each [_ client (ipairs (vim.lsp.get_clients {:bufnr buf :name :zls}))]
    (let [params {:textDocument (vim.lsp.util.make_text_document_params buf)
                  :range {:start {:line 0 :character 0}
                          :end {:line (vim.api.nvim_buf_line_count buf)
                                :character 0}}
                  :context {:only [kind] :diagnostics []}}
          res (client:request_sync :textDocument/codeAction params 1000 buf)]
      (each [_ action (ipairs (or (and res res.result) []))]
        (when action.edit
          (vim.lsp.util.apply_workspace_edit action.edit client.offset_encoding))))))

(vim.api.nvim_create_autocmd :BufWritePre
                             {: group
                              :buffer 0
                              :callback (fn [args]
                                          (when vim.g.zig_organise_imports
                                            (apply_source_action args.buf
                                                                 :source.organizeImports))
                                          (when vim.g.zig_fix_all
                                            (apply_source_action args.buf
                                                                 :source.fixAll)))})

;; :make, <leader>mb, <leader>mr and <leader>mt run zig build and fill the
;; quickfix list. kept are the error and note lines, a failed test or panic
;; with its stack trace minus the frames in zig's std. the build tree, source
;; excerpts and reference trace go
(set vim.bo.errorformat (table.concat ["%f:%l:%c: %trror: %m"
                                       "%f:%l:%c: %tote: %m"
                                       "%+Gerror: '%.%#' failed:"
                                       "%+Gthread %.%# panic: %.%#"
                                       "%-G%\\s%#%.%#/lib/zig/%.%#"
                                       "%\\s%#%f:%l:%c: 0x%*[0-9a-f] in %m"
                                       "%-G%.%#"]
                                      ","))

(set vim.b.test_cmd "zig build test")
(set vim.b.test_filter :-Dtest-filter=)

;; the build.zig zig build would use, the one up from the cwd
(fn build_file []
  (. (vim.fs.find :build.zig {:upward true :path (vim.fn.getcwd)}) 1))

;; a zig script starts with //usr/bin/env sh -c ... and builds itself when
;; sh runs it, the `script` snippet makes one
(fn script? [buf]
  (let [first (. (vim.api.nvim_buf_get_lines buf 0 1 false) 1)]
    (and first (vim.startswith first "//usr/bin/env ") true)))

;; a script runs as itself, its compile errors and panics come back from the
;; terminal into quickfix. with no build.zig, :make, <leader>mb and
;; <leader>mr work on the file alone. looked up again when the cwd changes,
;; the buffer comes back or it is written
(fn set_build_cmds [buf]
  (let [file (vim.fn.shellescape (vim.api.nvim_buf_get_name buf) 1)]
    (if (script? buf)
        (do
          (tset vim.bo buf :makeprg (.. "sh " file))
          (tset vim.b buf :build_cmd nil)
          (tset vim.b buf :run_cmd (.. "sh " file)))
        (build_file)
        (do
          (tset vim.bo buf :makeprg "zig build $*")
          (tset vim.b buf :build_cmd "zig build")
          (tset vim.b buf :run_cmd
                "zig build run -freference-trace=10 -j$(nproc)"))
        (do
          (tset vim.bo buf :makeprg (.. "zig build-exe -fno-emit-bin " file))
          (tset vim.b buf :build_cmd (.. "zig build-exe -fno-emit-bin " file))
          (tset vim.b buf :run_cmd (.. "zig run -freference-trace=10 " file))))))

(set_build_cmds (vim.api.nvim_get_current_buf))

;; one for all zig buffers, made again (and cleared) by each new one
(vim.api.nvim_create_autocmd [:BufEnter :BufWritePost :DirChanged]
                             {:group (vim.api.nvim_create_augroup :zig_build_cmds
                                                                  {:clear true})
                              :callback #(when (= vim.bo.filetype :zig)
                                           (set_build_cmds (vim.api.nvim_get_current_buf)))})

;; test "name" {} or test decl {}
(fn test_name []
  (let [node (current_node)
        test (if (and node (= (node:type) :test_declaration)) node
                 (find_ancestor_by_type node :test_declaration))
        name (and test (test:named_child 0))]
    (case (and name (name:type))
      :identifier (text_of name)
      :string (let [content (child_of_type name :string_content)]
                (and content (text_of content))))))

;; zig build test when the file is in the build and build.zig has the
;; test-filter option (the new file template does). otherwise zig test on the
;; file alone, in a terminal at the bottom, which works for a file outside any
;; project too
(fn zig_test_at []
  (let [name (test_name)
        file (vim.api.nvim_buf_get_name 0)
        build (build_file)
        in_build (and build
                      (vim.startswith file (.. (vim.fs.dirname build) "/")))
        filters (and in_build
                     (: (table.concat (vim.fn.readfile build) "\n") :find
                        "\"test-filter\"" 1 true))]
    (if (and in_build (or filters (not name))) {: name}
        {:term (.. "zig test " (vim.fn.shellescape file 1)
                   (if name
                       (.. " --test-filter " (vim.fn.shellescape name 1))
                       ""))})))

(when (and _G.Utils _G.Utils.test_at)
  (tset _G.Utils.test_at :zig zig_test_at))

;; pick a step from zig build -l, it becomes the run_cmd so <leader>mr does it
;; again
(fn zig_pick_step []
  (vim.system [:zig :build :-l] {:text true}
              (vim.schedule_wrap (fn [out]
                                   (if (not= 0 out.code)
                                       (vim.notify out.stderr
                                                   vim.log.levels.ERROR)
                                       (let [steps (icollect [_ line (ipairs (vim.split out.stdout
                                                                                        "\n"))]
                                                     (line:match "^%s+(%S+)"))]
                                         (vim.ui.select steps
                                                        {:prompt "zig build step"}
                                                        (fn [step]
                                                          (when step
                                                            (set vim.g.run_cmd
                                                                 (.. "zig build "
                                                                     step))
                                                            (_G.Utils.run))))))))))

(vim.keymap.set :n :<leader>ms zig_pick_step
                {:buffer 0 :desc "zig build step into run_cmd"})
