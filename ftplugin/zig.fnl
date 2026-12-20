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

(fn add_discard [fn_node name]
  (let [body (field fn_node :body)
        (_ _ end_row) (body:range)
        (brow bcol) (body:start)
        indent (line_indent (fn_node:start))
        one_line (= brow end_row)]
    ;; a recursive call already uses the name, and zig rejects a discard of
    ;; a used parameter
    (when (not (uses body name))
      (insert_text brow (+ bcol 1)
                   (.. "\n" indent "    _ = " name ";"
                       (if one_line (.. "\n" indent) ""))))))

(fn add_param [found name type]
  (let [params (child_of_type found :parameters)
        [row col] (edit_callers found
                                (add_arg name (has_self params)
                                         (params:named_child_count))
                                (.. "added " name " to"))
        fn_node (refind_fn row col)
        params (child_of_type fn_node :parameters)
        (prow pcol) (params:start)
        param (.. name ": " type)]
    ;; the body comes after the params, edit it first so the params
    ;; position still holds
    (add_discard fn_node name)
    ;; after self in methods, so obj.method() calls stay valid
    (let [first (has_self params)]
      (if first
          (let [(srow scol) (first:end_)]
            (insert_text srow scol (.. ", " param)))
          (insert_text prow (+ pcol 1)
                       (if (= 0 (params:named_child_count)) param
                           (.. param ", ")))))))

;; the other way: out of the discard add_param put in and the parameter
;; list. row and col are where the function's name is
(fn drop_param [row col name index]
  (let [fn_node (refind_fn row col)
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

;; out of the calls too
(fn remove_param [found name index]
  (let [params (child_of_type found :parameters)
        [row col] (edit_callers found
                                (remove_arg index (has_self params)
                                            (params:named_child_count))
                                (.. "took " name " out of"))]
    (drop_param row col name index)))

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
  (let [seen (collect [_ n (ipairs existing)] n
               true)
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
                                          "(variable_declaration . (identifier) @name)")]
    (accumulate [found nil _ decl (query:iter_captures (tree:root) 0)]
      (or found (when (= (text_of decl) name)
                  (: (decl:parent) :named_child 1))))))

;; the value after =, `const x: T = v` has the type in between
(fn decl_init [decl]
  (let [last (decl:named_child (- (decl:named_child_count) 1))
        type (field decl :type)]
    (when (and (= (decl:type) :variable_declaration) last
               (not (and type (last:equal type))))
      last)))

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

;; a value after the type, `n: u32 = 0`. align(..) is no value
(fn default? [child]
  (accumulate [found false c (child:iter_children)]
    (or found (= (c:type) "="))))

(fn container_fields [node]
  (icollect [child (node:iter_children)]
    (let [name (field child :name)
          type (field child :type)]
      ;; `_` makes an enum non-exhaustive, it is no field. `struct {}` parses
      ;; as one field with a missing name
      (when (and (= (child:type) :container_field) (not (child:has_error))
                 (not= (text_of name) "_"))
        {:name (text_of name)
         :type (and type (resolve (text_of type)))
         :text (and type (text_of type))
         :default (default? child)}))))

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
          (type:match :^comptime_) (type:match :^c_))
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
      {:kind :map : key : value} (let [(k ktype) (deref :e.key_ptr.* key)
                                       (v vtype) (deref :e.value_ptr.* value)]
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
                         (.. "for (" expr (if (= kind :list) :.items "")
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

;; init and deinit for a struct, from its fields
; const Lexer = struct {
;     gpa: std.mem.Allocator,
;     src: []const u8,
;     lines: std.ArrayList([]const u8),
;     line: usize = 1,
; };
;
; // Make_Init and Make_Deinit
;
;     pub fn init(gpa: std.mem.Allocator, src: []const u8) @This() {
;         return .{ .gpa = gpa, .src = src, .lines = .empty };
;     }
;
;     pub fn deinit(self: *@This()) void {
;         for (self.lines.items) |s| self.gpa.free(s);
;         self.lines.deinit(self.gpa);
;         self.* = undefined;
;     }
;
; they only show up while the struct has none, so hand edits stay
(fn allocator? [type]
  (or (= type :std.mem.Allocator) (= type :mem.Allocator)))

;; resolving is slow, only for a type that can be one
(fn allocator_text? [text]
  (and (text:match :Allocator$)
       (or (allocator? text) (allocator? (resolve text)))))

;; std lists and maps own their memory. the managed ones keep their
;; allocator, deinit() takes none
(fn owner [type]
  (let [name (or (type:match "^([%w_%.]+)%(") type)
        value (and (not (vim.startswith name :std.)) (name:match "%u%w*$")
                   (decl_value name))]
    (if (and value (. containers (value:type))) nil
        (or (name:match :Managed$) (= name :std.BufMap) (= name :std.BufSet)
            (and (name:match :HashMap$) (not (name:match :ArrayHashMap$)))
            (name:match :ArenaAllocator$) (name:match :DynamicBitSet$))
        :managed (or (name:match "ArrayList%w*$")
                    (name:match "array_list%.%w+$") (name:match "HashMap%w*$")
                    (name:match "hash_map%.%w+$") (name:match :Deque$)
                    (name:match :Dequeue$) (name:match :PriorityQueue$)
                    (name:match :DynamicBitSetUnmanaged$))
        :unmanaged)))

;; what Make_Init sets an owner to, nil when it has to come in as a param
(fn owner_init [type alloc]
  (let [name (or (type:match "^([%w_%.]+)%(") type)]
    (case (owner type)
      :unmanaged (if (name:match :DynamicBitSetUnmanaged$) ".{}" :.empty)
      :managed (when (not (name:match :DynamicBitSet$))
                 (.. ".init(" alloc ")")))))

;; a MultiArrayList has no .items
(fn list_elem [type]
  (let [list (and (not (type:match "MultiArrayList%(")) (collection type))]
    (when (and list (= list.kind :list))
      list.elem)))

;; the deinit of a type in this file
(fn deinit_of [type]
  (let [value (and (type:match "^[%w_%.]+$") (decl_value type))]
    (and value (. containers (value:type)) (container_method value :deinit))))

(fn allocator_field [fields]
  (accumulate [found nil _ f (ipairs fields)]
    (or found (and f.type (allocator? f.type) f.name))))

;; what a deinit takes after self, allocators get `alloc`. the first param
;; that is no allocator comes second, nothing here can pass it, then
;; whether an allocator is in there
(fn deinit_args [fn_node alloc]
  (let [params (child_of_type fn_node :parameters)
        args []]
    (var missing nil)
    (var needs false)
    (for [i 1 (- (params:named_child_count) 1)]
      (let [p (params:named_child i)
            type (field p :type)]
        (if (and type (allocator_text? (text_of type)))
            (do
              (set needs true)
              (table.insert args alloc))
            (set missing (or missing (text_of (field p :name)))))))
    (values (table.concat args ", ") missing needs)))

;; a loop or an if around the lines that free one item. comments do not
;; use the capture, they go before it with the item spelled out
(fn wrap_free [head item spelled body]
  (let [notes (icollect [_ l (ipairs body)]
                (when (l:match "^//")
                  (pick-values 1
                               (l:gsub (.. "TODO: " item "%.")
                                       (.. "TODO: " spelled ".")))))
        code (icollect [_ l (ipairs body)]
               (when (not (l:match "^//")) l))]
    (if (= 1 (length code)) (table.insert notes (.. head " " (. code 1)))
        (< 1 (length code))
        (do
          (table.insert notes (.. head " {"))
          (vim.list_extend notes (indent_lines code))
          (table.insert notes "}")))
    notes))

;; the first of `names` nothing around uses, it is taken then
(fn pick_name [taken names]
  (let [name (accumulate [found nil _ n (ipairs names)]
               (or found (when (not (. taken n)) n)))]
    (tset taken name true)
    name))

;; statements that free `expr`, none for pointers and plain values. captures
;; get names not in `taken`
(fn free_lines [expr type alloc taken]
  (let [inner (type:match "^%?(.+)$")
        own (deinit_of type)
        elem (list_elem type)
        item #(pick_name taken [:v :item :v2 :v3 :v4 :v5])
        lines []]
    (if inner
        (let [v (item)]
          (vim.list_extend lines
                           (wrap_free (.. "if (" expr ") |*" v "|") v
                                      (.. expr ".?")
                                      (free_lines v inner alloc taken))))
        (pointee type)
        nil
        own
        (let [(args missing) (deinit_args own alloc)]
          (table.insert lines
                        (if missing
                            (.. "// TODO: " expr ".deinit needs " missing)
                            (.. expr ".deinit(" args ");"))))
        (owner type)
        (do
          (if (and elem (or (elem:match "^%[%]") (elem:match "^%[:")))
              (let [s (pick_name taken [:s :str :s2])]
                (table.insert lines
                              (.. "for (" expr ".items) |" s "| " alloc
                                  ".free(" s ");")))
              elem
              (let [v (item)]
                (vim.list_extend lines
                                 (wrap_free (.. "for (" expr ".items) |*" v "|")
                                            v (.. expr ".items[i]")
                                            (free_lines v elem alloc taken)))))
          (table.insert lines
                        (.. expr ".deinit("
                            (if (= (owner type) :managed) "" alloc) ");"))))
    lines))

(fn word? [line name]
  (line:find (.. "%f[%w_]" name "%f[^%w_]")))

(local primitives {:type true
                   :void true
                   :bool true
                   :anytype true
                   :anyerror true
                   :anyopaque true
                   :anyframe true
                   :noreturn true
                   :usize true
                   :isize true
                   :comptime_int true
                   :comptime_float true
                   :true true
                   :false true
                   :null true
                   :undefined true})

(fn primitive? [name]
  (or (. primitives name) (name:match "^[iuf]%d+$") (name:match "^c_%l+$")))

;; the names a param in `node` could shadow: decls of the types and
;; functions around it, up to the file, and the params of those functions
(fn scope_names [node]
  (let [out {}]
    (var n node)
    (while n
      (each [child (n:iter_children)]
        (let [name (case (child:type)
                     :function_declaration (field child :name)
                     :variable_declaration (child:named_child 0))]
          (when name
            (tset out (text_of name) true))))
      (when (= (n:type) :function_declaration)
        (each [p (: (child_of_type n :parameters) :iter_children)]
          (let [name (and (= (p:type) :parameter) (field p :name))]
            (when name
              (tset out (text_of name) true)))))
      (set n (n:parent)))
    out))

;; `name`, or name_ when that would shadow something. @"x" becomes @"x_"
(fn free_name [taken name]
  (var n name)
  (while (or (. taken n) (primitive? n))
    (set n (if (vim.endswith n "\"") (.. (n:sub 1 -2) "_\"") (.. n "_"))))
  (tset taken n true)
  n)

;; fields with a value are left to it, an allocator with one too
(fn gen_init [node]
  (let [fields (icollect [_ f (ipairs (container_fields node))]
                 (when (not f.default) f))
        taken (scope_names node)
        alloc_field (allocator_field fields)
        gpa (and (not alloc_field)
                 (accumulate [any false _ f (ipairs fields)]
                   (or any
                       (and (= (owner f.type) :managed) (owner_init f.type "")
                            true))) (free_name taken :gpa))
        names (collect [_ f (ipairs fields)]
                (when (not (owner_init f.type ""))
                  (values f.name (free_name taken f.name))))
        alloc (or gpa (. names alloc_field))
        params (if gpa [(.. gpa ": std.mem.Allocator")] [])
        inits []]
    (each [_ f (ipairs fields)]
      (case (owner_init f.type alloc)
        value (table.insert inits (.. "." f.name " = " value))
        _ (let [name (. names f.name)]
            (table.insert params (.. name ": " f.text))
            (table.insert inits (.. "." f.name " = " name)))))
    (let [body (if (= 0 (length inits)) ["return .{};"] (> (length inits) 3)
                   (doto ["return .{"]
                     (vim.list_extend (icollect [_ i (ipairs inits)]
                                        (.. "    " i ",")))
                     (table.insert "};"))
                   [(.. "return .{ " (table.concat inits ", ") " };")])]
      (insert_method node
                     (method_lines (.. "init(" (table.concat params ", ")
                                       ") @This()")
                                   body true
                                   (.. (line_indent (node:start)) "    "))))))

;; from the last field to the first, the way they would go in a defer
(fn gen_deinit [node]
  (let [fields (container_fields node)
        alloc_field (allocator_field fields)
        taken (scope_names node)
        gpa (free_name taken :gpa)
        alloc (if alloc_field (.. :self. alloc_field) gpa)
        body []]
    (tset taken :self true)
    (for [i (length fields) 1 -1]
      (let [f (. fields i)]
        (when (and f.type (not (allocator? f.type)))
          ;; each field's loops are apart, the names can come back
          (vim.list_extend body
                           (free_lines (.. :self. f.name) f.type alloc
                                       (vim.deepcopy taken))))))
    (table.insert body "self.* = undefined;")
    (let [uses_gpa (and (not alloc_field)
                        (accumulate [any false _ line (ipairs body)]
                          (or any
                              (and (not (line:match "^%s*//")) (word? line gpa)))))]
      (insert_method node
                     (method_lines (.. "deinit(self: *@This()"
                                       (if uses_gpa
                                           (.. ", " gpa ": std.mem.Allocator")
                                           "")
                                       ") void")
                                   body true
                                   (.. (line_indent (node:start)) "    "))))))

(fn struct_at [node]
  (let [found (container_at node)]
    (when (and found (= (found:type) :struct_declaration) (generates? found))
      found)))

(fn zig_gen_struct [gen]
  (let [node (struct_at (current_node))]
    (if node (gen node) (vim.notify "not in a struct" vim.log.levels.WARN))))

(fn struct_actions [node]
  (let [actions []]
    (when (not (container_method node :init))
      (table.insert actions
                    {:title :Make_Init :action #(zig_gen_struct gen_init)}))
    (when (not (container_method node :deinit))
      (table.insert actions
                    {:title :Make_Deinit :action #(zig_gen_struct gen_deinit)}))
    actions))

;; self for a function in a struct, union or enum. unlike the params above,
;; callers are left as they are
(fn method? [fn_node]
  (let [parent (fn_node:parent)]
    (and parent (. containers (parent:type)) true)))

(fn zig_self [what]
  (let [fn_node (current_fn)
        params (and fn_node (child_of_type fn_node :parameters))
        self (and params (has_self params))
        type (and self (field self :type))]
    (case what
      :add (let [(prow pcol) (params:start)]
             (add_discard fn_node :self)
             (insert_text prow (+ pcol 1)
                          (.. "self: *@This()"
                              (if (= 0 (params:named_child_count)) "" ", "))))
      :remove (let [(row col) (: (field fn_node :name) :start)]
                (drop_param row col :self 0))
      :pointer (replace_node type (.. "*" (text_of type)))
      :value (replace_node type (pointee (text_of type))))))

;; a use of `name` other than the `_ = name;` add_discard puts in
(fn used? [node name]
  (accumulate [found false child (node:iter_children)]
    (or found (if (and (= (child:type) :identifier) (= (text_of child) name))
                  (let [(r) (child:start)]
                    (not (: (. (vim.api.nvim_buf_get_lines 0 r (+ r 1) false) 1)
                            :match (.. "^%s*_ = " name ";%s*$"))))
                  (used? child name)))))

(fn self_actions [fn_node]
  (let [self (has_self (child_of_type fn_node :parameters))
        type (and self (field self :type))
        actions []]
    (if (not self)
        (table.insert actions {:title :Add_Self :action #(zig_self :add)})
        (do
          (when (not (used? (field fn_node :body) :self))
            (table.insert actions
                          {:title :Remove_Self :action #(zig_self :remove)}))
          (when (and type (not= (text_of type) :anytype))
            (table.insert actions
                          (if (pointee (text_of type))
                              {:title :Self_Value :action #(zig_self :value)}
                              {:title :Self_Pointer
                               :action #(zig_self :pointer)})))))
    actions))

;; defer for a local made with .empty or init
; var list: std.ArrayList(u8) = .empty;
; // Add_Defer
; defer list.deinit(gpa);
;
; the allocator is the function's, or self's, or gpa. managed lists and
; types of this file with a deinit get what their deinit takes
(fn self_allocator [fn_node params]
  (let [parent (fn_node:parent)]
    (when (and (has_self params) parent (. containers (parent:type)))
      (accumulate [found nil child (parent:iter_children)]
        (or found
            (let [type (field child :type)]
              (when (and (= (child:type) :container_field) type
                         (allocator_text? (text_of type)))
                (.. :self. (text_of (field child :name))))))))))

;; a local before `decl` in its blocks holding an allocator, the nearest
;; one: `const a = std.testing.allocator`, `arena.allocator()` or a typed
;; Allocator
(fn local_allocator [decl]
  (let [(dr) (decl:start)]
    (var found nil)
    (var n (decl:parent))
    (while (and n (not found) (= (n:type) :block))
      (each [child (n:iter_children)]
        (let [(cr) (child:start)
              local? (= (child:type) :variable_declaration)
              type (and local? (field child :type))
              value (and local? (decl_init child))
              text (and value (text_of value))]
          (when (and local? (< cr dr)
                     (if type (allocator_text? (text_of type))
                         (and text
                              (or (text:match :allocator$)
                                  (text:match "allocator%s*%(%s*%)$")))))
            (set found (text_of (child:named_child 0))))))
      ;; a block in an if or a loop is one more parent up
      (set n (n:parent))
      (while (and n (not= (n:type) :block)
                  (not= (n:type) :function_declaration)
                  (not= (n:type) :test_declaration))
        (set n (n:parent))))
    found))

;; a param, a local, self's field, or the testing one in a test
(fn fn_allocator [fn_node decl]
  (let [params (child_of_type fn_node :parameters)
        param (and params (accumulate [found nil p (params:iter_children)]
                            (or found
                                (let [type (and (= (p:type) :parameter)
                                                (field p :type))
                                      name (and type (text_of (field p :name)))]
                                  (when (and type (not= name "_")
                                             (allocator_text? (text_of type)))
                                    name)))))]
    (or param (local_allocator decl)
        (and params (self_allocator fn_node params))
        (and (= (fn_node:type) :test_declaration) :std.testing.allocator))))

(fn local_decl [node]
  (let [decl (if (and node (= (node:type) :variable_declaration)) node
                 (find_ancestor_by_type node :variable_declaration))
        parent (and decl (decl:parent))]
    (when (and parent (= (parent:type) :block))
      decl)))

;; x.deinit(..) for `var x = .empty`, `X.empty` or `try X.init(..)`, nil
;; for any other declaration and when the args are not known
(fn deinit_call [decl fn_node]
  (let [name (text_of (decl:named_child 0))
        type (field decl :type)
        value (decl_init decl)
        text (if value (pick-values 1 (: (text_of value) :gsub "^try%s+" ""))
                 "")
        made_by (or (text:match "^(.-)%.init%w*%s*%b()$")
                    (text:match "^(.-)%.empty$"))
        type_text (resolve (if type (text_of type) (or made_by "")))
        same_file (and (type_text:match "^[%w_%.]+$") (decl_value type_text))
        own (deinit_of type_text)
        kind (owner type_text)
        alloc #(fn_allocator fn_node decl)]
    (when (and made_by (not= type_text "") (vim.startswith (text_of decl) :var))
      (if own
          (let [a (alloc)
                (args missing needs) (deinit_args own a)]
            (when (and (not missing) (or a (not needs)))
              (.. name ".deinit(" args ")")))
          same_file
          nil
          (= kind :managed)
          (.. name ".deinit()")
          (= kind :unmanaged)
          (let [a (alloc)]
            (when a
              (.. name ".deinit(" a ")")))))))

(fn deferred? [decl]
  (var next (decl:next_named_sibling))
  (while (and next (= (next:type) :comment))
    (set next (next:next_named_sibling)))
  (let [name (text_of (decl:named_child 0))]
    (and next (vim.startswith (pick-values 1 (: (text_of next) :gsub :^err ""))
                              (.. "defer " name ".deinit(")) true)))

;; the function or test the cursor is in
(fn scope_at [node]
  (if (and node (= (node:type) :function_declaration)) node
      (or (find_ancestor_by_type node :function_declaration)
          (find_ancestor_by_type node :test_declaration))))

(fn zig_add_defer [keyword]
  (let [fn_node (scope_at (current_node))
        decl (local_decl (current_node))
        call (and decl (deinit_call decl fn_node))
        (sr) (decl:start)
        (er) (decl:end_)]
    (vim.api.nvim_buf_set_lines 0 (+ er 1) (+ er 1) false
                                [(.. (line_indent sr) keyword " " call ";")])))

(fn defer_actions [fn_node node]
  (let [decl (local_decl node)]
    (if (and decl (deinit_call decl fn_node) (not (deferred? decl)))
        [{:title :Add_Defer :action #(zig_add_defer :defer)}
         {:title :Add_Errdefer :action #(zig_add_defer :errdefer)}]
        [])))

;; the tags a switch is missing, on a union or enum of this file
; switch (token) {
;     .LP => {},
; }
; // Fill_Switch
; switch (token) {
;     .LP => {},
;     .RP => {},
;     .NU => |v| {
;         _ = v;
;     },
; }
;
; self, its fields, params and locals with a type are looked up here, any
; other operand is left to zls when the action runs
(fn switch_at [node]
  (if (and node (= (node:type) :switch_expression)) node
      (find_ancestor_by_type node :switch_expression)))

;; what is in the parens, `sw: switch (x)` has the label first
(fn switch_operand [switch]
  (var open false)
  (accumulate [found nil child (switch:iter_children)]
    (or found (if (= (child:type) "(") (do
                                         (set open true)
                                         nil)
                  (and open (child:named)) child))))

;; the struct, union or enum around a node, the file for one at the top
(fn this_container [node]
  (var n node)
  (while (and n (not (. containers (n:type))) (not= (n:type) :source_file))
    (set n (n:parent)))
  n)

;; the declaration `name` means at `node`, from the inside out. a local
;; only counts when it comes before `before`
(fn lexical_decl [node name before]
  (let [(br) (if before (before:start) (values math.huge))]
    (var n node)
    (var found nil)
    (while (and n (not found))
      (each [child (n:iter_children)]
        (when (and (= (child:type) :variable_declaration)
                   (= (text_of (child:named_child 0)) name)
                   (or (not= (n:type) :block) (< (child:start) br)))
          (set found child)))
      (set n (n:parent)))
    found))

(fn this? [value]
  (and value (= (text_of value) "@This()")))

;; the node of a type in this file, looked up where `scope` is: Self of
;; `const Self = @This()`, a.B through the decls of a, aliases followed
(fn lookup_type [type scope depth]
  (let [bare (: (or (pointee type) type) :gsub "^%?" "")
        parts (vim.split bare "." {:plain true})]
    (if (bare:find "@This()" 1 true) (this_container scope)
        (or (> (or depth 0) 4) (not (bare:match "^[%w_%.]+$"))) nil
        (do
          (fn follow [decl]
            (let [value (and decl (decl_init decl))]
              (if (not value) nil (this? value) (this_container (decl:parent))
                  (. containers (value:type)) value
                  (or (= (value:type) :identifier)
                      (= (value:type) :field_expression))
                  (lookup_type (text_of value) (decl:parent) (+ (or depth 0) 1)))))
          (var found (follow (lexical_decl scope (. parts 1))))
          (for [i 2 (length parts) &until (not found)]
            (set found (follow (accumulate [hit nil child (found:iter_children)]
                                 (or hit
                                     (when (and (= (child:type)
                                                   :variable_declaration)
                                                (= (text_of (child:named_child 0))
                                                   (. parts i)))
                                       child))))))
          found))))

;; the type a function gives `name` at `at`: a param, or the nearest local
;; with a type before it
(fn local_type [fn_node name at]
  (let [params (child_of_type fn_node :parameters)
        i (and params (param_index params name))
        decl (and (not i) (lexical_decl (at:parent) name at))
        mine (and decl (vim.treesitter.is_ancestor fn_node decl))
        type (if i (field (params:named_child i) :type)
                 mine (field decl :type))]
    (and type (text_of type))))

(fn type_container [type scope]
  (let [value (or (lookup_type type scope)
                  (let [bare (: (or (pointee type) type) :gsub "^%?" "")]
                    (and (bare:match "^[%w_%.]+$") (decl_value (resolve bare)))))]
    (and value (or (. containers (value:type)) (= (value:type) :source_file))
         value)))

;; self.stk.top is self's type, then the type of its field stk, then of top.
;; the type text comes second, the type of the last part
(fn operand_container [fn_node operand]
  (let [parts (vim.split (pick-values 1 (: (text_of operand) :gsub "%.%*$" ""))
                         "." {:plain true})
        head (local_type fn_node (. parts 1) operand)]
    (var type head)
    (var found (and head (type_container head fn_node)))
    (for [i 2 (length parts) &until (not found)]
      (let [f (accumulate [hit nil _ f (ipairs (container_fields found))]
                (or hit (when (= f.name (. parts i)) f)))]
        (set type (and f f.text))
        (set found (and f f.text (type_container f.text found)))))
    (values found type)))

;; ints, floats, bools, slices and the like
(fn plain_type? [type]
  (let [bare (: (or (pointee type) type) :gsub "^%?" "")]
    (or (primitive? bare) (bare:match "^%[") (bare:match "^error[{.]")
        (= bare :anyerror))))

;; the tags of the prongs before =>, and whether one is else or _. Tag.a
;; counts as .a
(fn switch_tags [switch]
  (let [tags {}]
    (var other false)
    (each [prong (switch:iter_children)]
      (when (= (prong:type) :switch_case)
        (if (: (text_of prong) :match "^[%w%s]*else%s*=>") (set other true)
            (: (text_of prong) :match "^_%s*=>") (set other true)
            (each [item (prong:iter_children) &until (= (item:type) "=>")]
              (when (= (item:type) :field_expression)
                (tset tags (text_of (field item :member)) true))))))
    (values tags other)))

(fn missing_tags [switch container]
  (let [kind (. containers (container:type))
        tags (switch_tags switch)]
    (when (or (= kind :enum)
              (and (= kind :union) (not (untagged? kind container))))
      (icollect [_ f (ipairs (container_fields container))]
        (when (not (. tags f.name)) f)))))

;; where zls says the type of what is at row, col is declared
(fn type_definition [client row col]
  (let [line (. (vim.api.nvim_buf_get_lines 0 row (+ row 1) false) 1)
        req {:textDocument (vim.lsp.util.make_text_document_params 0)
             :position {:line row
                        :character (vim.str_utfindex line
                                                     client.offset_encoding col
                                                     false)}}
        ask #(let [res (client:request_sync :textDocument/typeDefinition req
                                            2000 0)]
               ;; one Location or a list of them
               (case (and res res.result)
                 {: uri &as one} one
                 list (. list 1)))]
    ;; right after an edit zls answers with nothing for a while
    (faccumulate [loc nil i 1 3 &until loc]
      (do
        (when (> i 1) (vim.wait 200))
        (ask)))))

;; the union or enum zls says the operand is, when it is in this buffer. at
;; the end of the operand, so self.x asks about x. `const Self = @This()`
;; is the type around it
(fn zls_container [operand]
  (let [(row col) (operand:end_)
        client (. (vim.lsp.get_clients {:bufnr 0 :name :zls}) 1)
        loc (and client (type_definition client row (- col 1)))
        target (and loc (or loc.targetSelectionRange loc.range))]
    (when (and target (= (or loc.targetUri loc.uri) (vim.uri_from_bufnr 0)))
      (let [r target.start.line
            text (. (vim.api.nvim_buf_get_lines 0 r (+ r 1) false) 1)
            c (vim.str_byteindex text client.offset_encoding
                                 target.start.character false)
            parser (vim.treesitter.get_parser 0 :zig)
            at (parser:named_node_for_range [r c r c])
            decl (and at (at:parent))
            node (container_at at)]
        (if (and decl (= (decl:type) :variable_declaration)
                 (this? (decl_init decl)))
            (this_container (decl:parent))
            node
            (let [(nr nc) (node:start)]
              (when (and (= nr r) (= nc c))
                node)))))))

;; a switch whose value is used needs prongs of that type, @panic fits any
(fn value_switch? [node]
  (let [parent (node:parent)
        t (and parent (parent:type))]
    (if (or (= t :block) (= t :if_statement) (= t :for_statement)
            (= t :while_statement) (= t :labeled_statement)
            (= t :expression_statement) (= t :defer_statement)
            (= t :errdefer_statement))
        false
        (= t :switch_case)
        (value_switch? (parent:parent))
        true)))

;; v, or another name when the function already has a v
(fn capture_name [switch fn_node]
  (let [taken (scope_names switch)]
    (fn walk [node]
      (each [child name (node:iter_children)]
        (if (= name :member) nil
            (= (child:type) :identifier) (tset taken (text_of child) true)
            (walk child))))

    (walk fn_node)
    (accumulate [found nil _ n (ipairs [:v :payload :v2 :v3 :v4 :v5])]
      (or found (when (not (. taken n)) n)))))

(fn prong_lines [f value? capture]
  (let [tag (.. "." f.name " => ")]
    (if value? [(.. tag "@panic(\"todo\"),")] (no_value? f) [(.. tag "{},")]
        [(.. tag "|" capture "| {") (.. "    _ = " capture ";") "},"])))

(fn zig_fill_switch []
  (let [fn_node (scope_at (current_node))
        switch (switch_at (current_node))
        operand (and switch (switch_operand switch))
        container (and operand
                       (or (operand_container fn_node operand)
                           (zls_container operand)))
        missing (and container (missing_tags switch container))]
    (if (not switch) (vim.notify "not in a switch" vim.log.levels.WARN)
        (not container) (vim.notify (.. "no union or enum in this file for "
                                       (text_of operand))
                                   vim.log.levels.WARN)
        (not missing) (vim.notify "not a tagged union or enum"
                                 vim.log.levels.WARN)
        (= 0 (length missing)) (vim.notify "no tags missing")
        (let [open (child_of_type switch "{")
              close (switch:child (- (switch:child_count) 1))
              last (close:prev_sibling)
              cases (icollect [c (switch:iter_children)]
                      (when (= (c:type) :switch_case) c))
              last_case (. cases (length cases))
              indent (.. (line_indent (switch:start)) "    ")
              value? (value_switch? switch)
              capture (capture_name switch fn_node)
              lines []
              (or_ oc) (open:end_)
              (er ec) (last:end_)
              (cr cc) (close:start)]
          (each [_ f (ipairs missing)]
            (each [_ line (ipairs (prong_lines f value? capture))]
              (table.insert lines (.. indent line))))
          (when (nonexhaustive? container)
            (table.insert lines
                          (.. indent "_ => "
                              (if value? "@panic(\"todo\")," "{},"))))
          (if (= or_ cr)
              ;; { .a => 1 } on one line, each prong goes on its own
              (let [old (icollect [_ c (ipairs cases)]
                          (.. indent (text_of c) ","))]
                (vim.api.nvim_buf_set_text 0 or_ oc cr cc
                                           (vim.split (.. "\n"
                                                          (table.concat (vim.list_extend old
                                                                                         lines)
                                                                        "\n")
                                                          "\n" (indent:sub 5))
                                                      "\n")))
              (do
                ;; the brace is after the last prong, edit it first
                (vim.api.nvim_buf_set_text 0 er ec cr cc
                                           (vim.split (.. "\n"
                                                          (table.concat lines
                                                                        "\n")
                                                          "\n" (indent:sub 5))
                                                      "\n"))
                (when (and last_case
                           (not= (: (last_case:next_sibling) :type) ","))
                  (let [(lr lc) (last_case:end_)]
                    (insert_text lr lc ",")))))))))

;; while listing there is no zls, an operand it would have to look up shows
;; the action anyway. a call or an operand of a plain type does not
(fn switch_actions [fn_node node]
  (let [switch (switch_at node)
        operand (and switch (switch_operand switch))
        (_ other) (if switch (switch_tags switch) (values nil true))
        (container type) (if (and (not other) operand)
                             (operand_container fn_node operand))
        missing (and container (missing_tags switch container))]
    (if (and (not other) operand (not= (operand:type) :call_expression)
             (not (and type (not container) (plain_type? type)))
             (or (not container) (and missing (< 0 (length missing)))))
        [{:title :Fill_Switch :action zig_fill_switch}]
        [])))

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
    (when (method? fn_node)
      (vim.list_extend actions (self_actions fn_node)))
    (vim.list_extend actions (defer_actions fn_node node))
    (vim.list_extend actions (switch_actions fn_node node))))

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

;; pub on a declaration, Pub_Needed for what a type shows outside, and
;; Move_To_File for a struct of the file
; const Machine = struct { .. };
;
; // Move_To_File
;
; // Machine.zig, the struct as a file
; const Machine = @This();
;
; const std = @import("std");
; const Ast = @import("main.zig").Ast;
;
; gpa: std.mem.Allocator,
; ..
;
; // main.zig
; const Machine = @import("Machine.zig");
(fn decl? [node]
  (or (= (node:type) :function_declaration)
      (= (node:type) :variable_declaration)))

;; a fn or const of a type or of the file, the ones that can be pub
(fn member_decl? [node]
  (let [parent (node:parent)]
    (and (decl? node) parent
         (or (= (parent:type) :source_file) (. containers (parent:type))) true)))

(fn decl_name [decl]
  (if (= (decl:type) :function_declaration) (field decl :name)
      (decl:named_child 0)))

(fn pub? [decl src]
  (vim.startswith (vim.treesitter.get_node_text decl (or src 0)) "pub "))

;; the member under the cursor. in the fields of a type there is none
(fn pub_decl_at [node]
  (var n node)
  (var found nil)
  (while (and n (not found))
    (if (member_decl? n) (set found n)
        (and (not= n node) (. containers (n:type))) (set n nil)
        (set n (n:parent))))
  found)

;; the decls in a type that are not pub, and in the types it holds
(fn private_decls [container src]
  (let [out []]
    (fn walk [node]
      (each [child (node:iter_children)]
        (when (decl? child)
          (when (not (pub? child src))
            (table.insert out child))
          (let [value (decl_init child)]
            (when (and value (. containers (value:type)))
              (walk value))))))

    (walk container)
    out))

;; from the bottom, so the positions above still hold
(fn add_pubs [buf decls]
  (let [starts (icollect [_ d (ipairs decls)] [(d:start)])]
    (table.sort starts
                (fn [a b]
                  (or (> (. a 1) (. b 1))
                      (and (= (. a 1) (. b 1)) (> (. a 2) (. b 2))))))
    (each [_ [r c] (ipairs starts)]
      (vim.api.nvim_buf_set_text buf r c r c ["pub "]))))

;; where zls sees the name used, every file. as in edit_callers the first
;; request is what makes zls look in other files, with retry a list with
;; only this file is asked for again
(fn references [decl retry]
  (let [name (decl_name decl)
        (row col) (name:start)
        line (. (vim.api.nvim_buf_get_lines 0 row (+ row 1) false) 1)
        uri (vim.uri_from_bufnr 0)
        found []]
    (each [_ client (ipairs (vim.lsp.get_clients {:bufnr 0 :name :zls}))]
      (let [req {:textDocument (vim.lsp.util.make_text_document_params 0)
                 :position {:line row
                            :character (vim.str_utfindex line
                                                         client.offset_encoding
                                                         col false)}
                 :context {:includeDeclaration false}}
            ask #(let [res (client:request_sync :textDocument/references req
                                                2000 0)]
                   (or (and res res.result) []))
            first (ask)
            refs (if (and retry (: (vim.iter first) :all #(= $.uri uri)))
                     (do
                       (vim.wait 300)
                       (ask))
                     first)]
        (each [_ loc (ipairs refs)]
          (table.insert found {:uri loc.uri :line loc.range.start.line}))))
    found))

;; the other zig files of the project, from the dir with build.zig down
(fn project_files [file]
  (let [root (or (vim.fs.root file :build.zig) (vim.fs.dirname file))
        skip #(let [base (vim.fs.basename $1)]
                (not (or (= base :.zig-cache) (= base :zig-out)
                         (vim.startswith base "."))))]
    (icollect [name kind (vim.fs.dir root {:depth 20 : skip})]
      (let [path (vim.fs.joinpath root name)]
        (when (and (= kind :file) (vim.endswith name :.zig) (not= path file))
          path)))))

(fn member_names_of [node src out]
  (each [child fname (node:iter_children)]
    (if (= fname :member)
        (tset out (vim.treesitter.get_node_text child src) true)
        (member_names_of child src out)))
  out)

;; every x.name and .name in the files that @import this one, name to the
;; file. what another file reaches of this one is among them
(fn used_outside [file]
  (let [file (vim.fs.normalize file)
        out {}]
    (each [_ path (ipairs (project_files file))]
      (let [fd (io.open path)
            text (and fd (fd:read :*a))]
        (when fd (fd:close))
        (when (and text
                   (accumulate [hit false rel (text:gmatch "@import%s*%(%s*\"([^\"]+)\"")]
                     (or hit
                         (= file
                            (vim.fs.normalize (vim.fs.joinpath (vim.fs.dirname path)
                                                               rel))))))
          (let [root (: (. (: (vim.treesitter.get_string_parser text :zig)
                              :parse) 1) :root)]
            (each [name (pairs (member_names_of root text {}))]
              (when (not (. out name))
                (tset out name path)))))))
    out))

(fn zig_add_pub []
  (let [decl (pub_decl_at (current_node))]
    (when decl
      (add_pubs 0 [decl]))))

;; std finds these by name, no reference shows
(local std_hooks {:format true
                  :jsonStringify true
                  :jsonParse true
                  :main true
                  :std_options true
                  :panic true})

(fn zig_remove_pub []
  (let [decl (pub_decl_at (current_node))
        name (and decl (text_of (decl_name decl)))
        uri (vim.uri_from_bufnr 0)
        ref (and decl (not (. std_hooks name))
                 (: (vim.iter (references decl true)) :find #(not= $.uri uri)))
        outside #(. (used_outside (vim.api.nvim_buf_get_name 0)) name)
        other (if ref (vim.uri_to_fname ref.uri)
                  (and decl (not (. std_hooks name))) (outside))]
    (when decl
      (if (. std_hooks name)
          (vim.notify (.. "std looks " name " up by name, left pub")
                      vim.log.levels.WARN)
          other
          (vim.notify (.. name " is used in " (vim.fs.basename other)
                          ", left pub")
                      vim.log.levels.WARN)
          (let [(r c) (decl:start)
                len (length (: (text_of decl) :match "^pub%s+"))]
            (vim.api.nvim_buf_set_text 0 r c r (+ c len) [""]))))))

;; a decl another file reaches as x.name gets pub, the type too. uses in
;; this file never need it
(fn zig_pub_needed []
  (let [container (container_at (current_node))
        used (used_outside (vim.api.nvim_buf_get_name 0))
        parent (container:parent)
        own (and (= (parent:type) :variable_declaration) (not (pub? parent))
                 parent)
        needed (if (and own (. used (text_of (decl_name own)))) [own] [])]
    (each [_ decl (ipairs (private_decls container))]
      (when (. used (text_of (decl_name decl)))
        (table.insert needed decl)))
    (add_pubs 0 needed)
    (vim.notify (.. "made " (length needed) " pub"))))

;; the struct of the file the cursor is in, packed and extern ones can not
;; be a file
(fn movable_struct [node]
  (var n node)
  (while (and n (n:parent) (not= (: (n:parent) :type) :source_file))
    (set n (n:parent)))
  (let [value (and n (n:parent) (= (n:type) :variable_declaration)
                   (decl_init n))]
    (when (and value (= (value:type) :struct_declaration)
               (vim.startswith (text_of value) :struct))
      n)))

;; names a node uses, without .member and the names of fields, fns,
;; params and consts
(fn names_used [node src out]
  (each [child fname (node:iter_children)]
    (if (= (child:type) :identifier)
        (when (not (or (= fname :member) (= fname :name)
                       (and (= (node:type) :variable_declaration)
                            (child:equal (node:named_child 0)))))
          (tset out (vim.treesitter.get_node_text child src) true))
        (names_used child src out)))
  out)

;; the name a.b(..).c starts with
(fn first_name [node src]
  (case (and node (node:type))
    :identifier (vim.treesitter.get_node_text node src)
    :field_expression (first_name (field node :object) src)
    :call_expression (first_name (field node :function) src)))

;; the names after a dot, x.name and .name(..), what one file can use of
;; another. std.x and the like are left out, `skip` has the imports
(fn member_names [node src skip out]
  (each [child fname (node:iter_children)]
    (if (= fname :member)
        (when (not (. skip (first_name (field node :object) src)))
          (tset out (vim.treesitter.get_node_text child src) true))
        (member_names child src skip out)))
  out)

(fn top_decls [root]
  (collect [child (root:iter_children)]
    (when (member_decl? child)
      (values (text_of (decl_name child)) child))))

;; @import("..") and what only names those, std.mem.Allocator or
;; std.ArrayList(u8), go to the new file as they are
(fn import? [decl decls]
  (let [value (decl_init decl)
        text (and value (text_of value))]
    (if (not value)
        false
        (text:match "^@import%(")
        true
        (and (not (text:find "@This" 1 true))
             (or (= (value:type) :identifier)
                 (= (value:type) :field_expression)
                 (= (value:type) :call_expression)))
        (accumulate [ok true n (pairs (names_used value 0 {}))]
          (and ok (. decls n) (import? (. decls n) decls)))
        false)))

;; which top level decls the body copies and which it imports from this
;; file. names the body declares itself are its own
(fn needed_decls [body decls name own]
  (let [copy {}
        import {}]
    (fn need [names]
      (each [n (pairs names)]
        (let [d (. decls n)]
          (when (and d (not= n name) (not (. copy n)) (not (. import n)))
            (if (import? d decls)
                (do
                  (tset copy n true)
                  (need (names_used (decl_init d) 0 {})))
                (tset import n true))))))

    (need (collect [n (pairs (names_used body 0 {}))]
            (when (not (?. own n :decl))
              (values n true))))
    (values copy import)))

;; the fields, fns and consts a struct has, :decl for the last two
(fn own_names [value]
  (collect [child (value:iter_children)]
    (let [name (if (= (child:type) :container_field) (field child :name)
                   (decl? child) (decl_name child))]
      (when name
        (values (text_of name) {:decl (decl? child)})))))

;; the /// lines right above a decl, as rows
(fn doc_rows [decl]
  (let [rows []
        (dr) (decl:start)]
    (var prev (decl:prev_sibling))
    (var row dr)
    (while (and prev (= (prev:type) :comment)
                (vim.startswith (text_of prev) "///") (= (+ (prev:start) 1) row))
      (set row (prev:start))
      (table.insert rows 1 row)
      (set prev (prev:prev_sibling)))
    rows))

;; the lines between { and }, one indent less
(fn body_lines [value]
  (let [open (child_of_type value "{")
        close (accumulate [last nil child (value:iter_children)]
                (if (= (child:type) "}") child last))
        (_ _ ob) (open:end_)
        (_ _ cb) (close:start)
        lines (vim.split (: (table.concat (vim.api.nvim_buf_get_lines 0 0 -1
                                                                      false)
                                          "\n")
                            :sub (+ ob 1) cb) "\n")
        indent (.. (line_indent (value:start)) "    ")]
    (when (and (> (length lines) 0) (= (vim.trim (. lines 1)) ""))
      (table.remove lines 1))
    (when (and (> (length lines) 0) (= (vim.trim (. lines (length lines))) ""))
      (table.remove lines))
    (icollect [_ line (ipairs lines)]
      (if (vim.startswith line indent) (line:sub (+ (length indent) 1))
          (vim.trim line)))))

;; why the struct can not go, or nil: a var of this file would be two vars,
;; and a name it brings along must not be one of the struct's own
(fn unmovable [name copy import decls own]
  (accumulate [why nil _ names (ipairs [copy import])]
    (or why (accumulate [w nil n (pairs names)]
              (or w (if (child_of_type (. decls n) :var)
                        (.. name " uses the var " n
                            " of this file, left as it is")
                        (. own n)
                        (.. n " is a name of this file and of " name
                            ", left as it is")))))))

;; Name.zig next to this file. the body uses what this file imports, copied,
;; and its other types through @import of this file. what one file uses of
;; the other gets pub, then this buffer is saved so both are on disk for zls
;; and zig build
(fn zig_move_to_file []
  (let [decl (movable_struct (current_node))
        name (text_of (decl_name decl))
        file (vim.api.nvim_buf_get_name 0)
        path (vim.fs.joinpath (vim.fs.dirname file) (.. name :.zig))
        root (decl:parent)
        own (own_names (decl_init decl))
        all (top_decls root)
        (copy import) (needed_decls (decl_init decl) all name own)
        why (unmovable name copy import all own)]
    (if (vim.uv.fs_stat path)
        (vim.notify (.. path " already exists") vim.log.levels.WARN)
        why
        (vim.notify why vim.log.levels.WARN)
        (let [docs (icollect [_ r (ipairs (doc_rows decl))]
                     (pick-values 1
                                  (: (. (vim.api.nvim_buf_get_lines 0 r (+ r 1)
                                                                    false)
                                        1)
                                     :gsub "^%s*///" "//!")))
              doc_start (. (doc_rows decl) 1)
              head (icollect [child (root:iter_children)]
                     (let [n (and (member_decl? child)
                                  (text_of (decl_name child)))]
                       (if (. copy n)
                           (pick-values 1
                                        (: (text_of child) :gsub "^pub%s+" ""))
                           (. import n)
                           (.. "const " n " = @import(\""
                               (vim.fs.basename file) "\")." n ";"))))
              lines (vim.split (table.concat [(.. "const " name " = @This();")
                                              (unpack head)]
                                             "\n")
                               "\n")
              _ (when (> (length head) 0) (table.insert lines 2 ""))
              start (+ (length lines) 1)
              _ (table.insert lines "")
              _ (vim.list_extend lines (body_lines (decl_init decl)))
              text (table.concat lines "\n")
              new_root (: (. (: (vim.treesitter.get_string_parser text :zig)
                                :parse) 1) :root)]
          (replace_node decl
                        (.. (if (pub? decl) "pub " "") "const " name
                            " = @import(\"" name ".zig\");"))
          (let [parser (vim.treesitter.get_parser 0 :zig)
                old_root (: (. (parser:parse) 1) :root)
                decls (top_decls old_root)
                ;; Name is an @import now, Name.x still means the new file
                imports (collect [n d (pairs decls)]
                          (when (and (not= n name) (import? d decls))
                            (values n true)))
                used_here (member_names old_root 0 imports {})
                used_there (member_names new_root text copy {})
                new_pubs (icollect [_ d (ipairs (private_decls new_root text))]
                           (when (and (>= (d:start) start)
                                      (. used_here
                                         (vim.treesitter.get_node_text (decl_name d)
                                                                       text)))
                             d))
                old_pubs []]
            (each [n (pairs import)]
              (when (not (pub? (. decls n)))
                (table.insert old_pubs (. decls n))))
            ;; x.name in the body can be on any type of this file, a field's
            ;; type of a field's type too
            (each [n d (pairs decls)]
              (let [value (decl_init d)]
                (when (and (not= n name) value (. containers (value:type)))
                  (each [_ inner (ipairs (private_decls value))]
                    (when (. used_there (text_of (decl_name inner)))
                      (table.insert old_pubs inner))))))
            (add_pubs 0 old_pubs)
            (when doc_start
              (vim.api.nvim_buf_set_lines 0 doc_start
                                          (+ doc_start (length docs)) false []))
            ;; the same from the bottom on the lines of the new file
            (table.sort new_pubs #(> ($1:start) ($2:start)))
            (each [_ d (ipairs new_pubs)]
              (let [(r c) (d:start)
                    line (. lines (+ r 1))]
                (tset lines (+ r 1)
                      (.. (line:sub 1 c) "pub " (line:sub (+ c 1))))))
            ;; the doc comment of the decl is the file's now
            (vim.fn.writefile (if (= 0 (length docs)) lines
                                  (doto docs
                                    (table.insert "")
                                    (vim.list_extend lines)))
                              path)
            ;; one line bodies come out as they were
            (pcall #(: (vim.system [:zig :fmt path]) :wait))
            (vim.cmd "silent update")
            (vim.notify (.. "moved " name " to " name ".zig, "
                            (+ (length old_pubs) (length new_pubs)) " made pub")))))))

;; Add_Pub or Remove_Pub on the declaration, Pub_Needed in a type with
;; decls that are not pub, Move_To_File in a struct of the file
(fn pub_actions [node container]
  (let [decl (pub_decl_at node)
        actions []]
    (when decl
      (table.insert actions
                    (if (pub? decl)
                        {:title :Remove_Pub :action zig_remove_pub}
                        {:title :Add_Pub :action zig_add_pub})))
    (when (and container (> (length (private_decls container)) 0))
      (table.insert actions {:title :Pub_Needed :action zig_pub_needed}))
    (when (and node (movable_struct node))
      (table.insert actions {:title :Move_To_File :action zig_move_to_file}))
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
    (let [test (and (not fn_node)
                    (find_ancestor_by_type node :test_declaration))
          actions (if (and fn_node (field fn_node :body))
                      (fn_actions fn_node node)
                      test
                      (doto (defer_actions test node)
                        (vim.list_extend (switch_actions test node)))
                      [])]
      (when (and container (generates? container))
        (vim.list_extend actions (method_actions container))
        (when (= (container:type) :struct_declaration)
          (vim.list_extend actions (struct_actions container))))
      (vim.list_extend actions (pub_actions node container))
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
