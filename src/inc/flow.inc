;;; ============================================================
;;;
;;; Control Flow
;;;
;;; ============================================================

;;; Macros that provide higher level control flow without resorting to
;;; throw-away labels, and generally improve readability.

;;; ============================================================
;;;
;;; Conditional Branching
;;;
;;; ============================================================

;;; * IF cond / ELSE_IF cond / ELSE / END_IF
;;; * IF cond GOTO target (or JUMP for forced long branch)
;;; * IF cond RETURN ... (with register-loading micro-syntax below)
;;; * IF cond THEN ... (single statement shortcut form)
;;;
;;; * DO / REDO_IF cond / CONTINUE_IF cond / BREAK_IF cond / WHILE cond
;;;   * or REPEAT / UNTIL cond if you prefer
;;;   * also IF cond REDO / CONTINUE / BREAK
;;; * DO / FOREVER (or REPEAT / FOREVER) for unconditional JMP
;;; * DO / DONE for non-looping blocks; useful with REDO_IF / BREAK_IF
;;; * RTS_IF cond
;;;
;;; Conditions take the form of:
;;; * flag tests
;;; * register comparisons
;;; * typed comparisons
;;;
;;; Flag tests: ZS ZC CS CC VS VC NS NC
;;; (Aliases: EQ, NE, ZERO, NOT_ZERO, LT, GE, POS, NEG, PLUS, MINUS)
;;;
;;; Register comparisons: <register> <operator> <argument>
;;; e.g. "IF A = #25"
;;; Operators: =, <>, <, >=
;;;
;;; Also: IN, BETWEEN (and NOT_IN, NOT_BETWEEN)
;;; e.g. "IF A IN #1, #2, #3"
;;; e.g. "IF A BETWEEN #'A', #'Z'"
;;;
;;; Typed comparisons: <type> <arg1> <operator> <arg2>
;;; Types: u8 u16 s16 u24
;;; Operators: =, <>, <, <=, >, >=
;;; e.g. "IF u16 rect::x1 > rect::x2"
;;; <arg1> can be prefixed with ++ or -- to pre-increment/decrement
;;;
;;; Conditions can be prepended with NOT to invert meaning.
;;; e.g. "IF NOT A = #25"
;;;
;;; Conditions can be joined with AND and OR.
;;; e.g. "IF CS AND A = #25"
;;; e.g. "IF A = #1 OR X = #2"
;;;
;;; ("NOT" has highest precedence, then "AND", then "OR")
;;;
;;; Conditions can optionally be preceded by one or more statements,
;;; terminated by a ':'.
;;; e.g. "IF BIT flag : NS"
;;; e.g. "WHILE INX : X < #10"
;;; e.g. "WHILE DEX : DEX : POS"
;;; e.g. "WHILE JSR GetNext : CC"

;;; ============================================================
;;; Infrastructure
;;; ============================================================

;;; Set context: `__flow_statement__` which is used in logging
;;; Any passed args are squashed into `f2_args`
.macro _FLOW_STATEMENT name,arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8
    .define __flow_statement__ name
    __FLOW_LOG__ name

    F2_PARSE_SQUASH_PARAMS arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8
    .define f2_force_longbranch 0
.endmacro

;;; Close context
.macro _FLOW_END_STATEMENT
    .undef f2_force_longbranch
    .undef f2_params
    .undef __flow_statement__
.endmacro

;;; Increment a numeric variable; if not initialized, treated as 0
.macro __INC_IDENT__ ident
    .if !(.defined(ident))
        ident .set 0
    .endif
        ident .set ident + 1
.endmacro

;;; Decrement a numeric variable
.macro __DEC_IDENT__ ident
        ident .set ident - 1
.endmacro

;;; Change to 1 to enable logging
.define __flow_debug__ 0

;;; If debugging enabled, log a message
.macro __FLOW_LOG__ msg
    .if __flow_debug__
        .out msg
    .endif
.endmacro

;;; ============================================================
;;; Expression Parsing and Code Generation
;;; ============================================================
;;;
;;; Condition Grammar:
;;;
;;;   cond  = bexpr ( ( "AND" | "OR" ) bexpr )*
;;;   bexpr = "NOT" bexpr | comp | test
;;;   comp  = type cexpr | reg binop rhs | reg "BETWEEN" lo "," hi | reg "IN" arg ( "," arg )*
;;;   reg   = "A" | "X" | "Y"
;;;   binop = "=" | "<>" | "<" | ">="
;;;   rhs   = /* any non-zero sequence of tokens excluding "AND" and "OR" */
;;;   test  = "CC" | "CS" | "NC" | "NS" | "VC" | "VS" | "ZC" | "ZS"
;;;   type  = "u8" "u16" "s16" "u24"
;;;   cexpr = lhs binop rhs
;;;   lhs   = /* any non-zero sequence of tokens excluding "=" | "<>" | "<" | ">=" */

;;; '@' is used for numeric variables so they do not interfere with
;;; cheap local labels in user code.

;;; NB: 'F2' is used as a prefix here as this represents the second
;;; from-scratch implementation, to handle AND/OR

::F2_SENSE_BIT = 0            ; "branch if true"  (like WHILE)
::F2_SENSE_BIF = 1            ; "branch if false" (like IF, UNTIL)

;;; --------------------------------------------------
;;; Error Reporting
;;; --------------------------------------------------

.macro F2_ERR message
        .error .sprintf("%s: %s", __flow_statement__, message)
        .fatal "Terminating parse after error"
        .exitmacro
.endmacro

.macro F2_ERR_UNREACHED
        F2_ERR "Unreachable code reached"
.endmacro

.macro F2_ERR_UNEXPECTED_TOKEN
        .define f2_tok .left(1, {f2_token_list})

        .if .match({f2_tok}, A)
          F2_ERR "Unexpected token: 'A'"
        .elseif .match({f2_tok}, X)
          F2_ERR "Unexpected token: 'X'"
        .elseif .match({f2_tok}, Y)
          F2_ERR "Unexpected token: 'Y'"
        .elseif .match({f2_tok}, {,})
          F2_ERR "Unexpected token: ','"
        .elseif .match({f2_tok}, some_ident)
          F2_ERR .sprintf("Unexpected token: identifier ('%s')", .string(f2_tok))
        .elseif .match({f2_tok}, 1234)
          F2_ERR .sprintf("Unexpected token: number (%d)", f2_tok)
        .else
          F2_ERR "Unexpected token"
        .endif

        .undef f2_tok
.endmacro

.macro F2_ERR_EXPECTED what
        .if .tcount({f2_token_list}) = 0
          F2_ERR .sprintf("Expected %s", what)
        .endif

        .define f2_tok .left(1, {f2_token_list})

        .if .match({f2_tok}, A)
          F2_ERR .sprintf("Expected %s, saw register 'A'", what)
        .elseif .match({f2_tok}, X)
          F2_ERR .sprintf("Expected %s, saw register 'X'", what)
        .elseif .match({f2_tok}, Y)
          F2_ERR .sprintf("Expected %s, saw register 'Y'", what)
        .elseif .match({f2_tok}, {,})
          F2_ERR .sprintf("Expected %s, saw comma (',')", what)
        .elseif .match({f2_tok}, some_ident)
          F2_ERR .sprintf("Expected %s, saw identifier ('%s')", what, .string(f2_tok))
        .elseif .match({f2_tok}, 1234)
          F2_ERR .sprintf("Expected %s, saw number (%d)", what, f2_tok)
        .else
          F2_ERR .sprintf("Expected %s", what)
        .endif

        .undef f2_tok
.endmacro

;;; --------------------------------------------------
;;; Code Generation
;;; --------------------------------------------------

;;; ----------------------------------------
;;; Low Level
;;; ----------------------------------------

.macro F2_EMIT p1,p2,p3,p4,p5,p6,p7,p8,p9
        .if !(.ismnemonic(.left(1, {p1})) || .definedmacro(.left(1, {p1})))
          F2_ERR .sprintf("%s not defined", .string(.left(1, {p1})))
        .endif

        .if .paramcount = 1
          p1
        .elseif .paramcount = 2
          p1,p2
        .elseif .paramcount = 3
          p1,p2,p3
        .elseif .paramcount = 4
          p1,p2,p3,p4
        .elseif .paramcount = 5
          p1,p2,p3,p4,p5
        .elseif .paramcount = 6
          p1,p2,p3,p4,p5,p6
        .elseif .paramcount = 7
          p1,p2,p3,p4,p5,p6,p7
        .elseif .paramcount = 8
          p1,p2,p3,p4,p5,p6,p7,p8
        .elseif .paramcount = 9
          p1,p2,p3,p4,p5,p6,p7,p8,p9
        .else
          F2_ERR_UNREACHED
        .endif
.endmacro

;;; Emit a branch (`bop`) to a target (`target`); `kind` provides a name to log (e.g. "stay")
.macro F2_CODEGEN_BRANCH bop, target, kind

        ;; Set `f2_opbop` to the opposite branch instruction of `bop`
        .if .xmatch({bop}, BCC)
          .define f2_opbop BCS
        .elseif .xmatch({bop}, BCS)
          .define f2_opbop BCC
        .elseif .xmatch({bop}, BVC)
          .define f2_opbop BVS
        .elseif .xmatch({bop}, BVS)
          .define f2_opbop BVC
        .elseif .xmatch({bop}, BPL)
          .define f2_opbop BMI
        .elseif .xmatch({bop}, BMI)
          .define f2_opbop BPL
        .elseif .xmatch({bop}, BEQ)
          .define f2_opbop BNE
        .elseif .xmatch({bop}, BNE)
          .define f2_opbop BEQ
        .else
          F2_ERR_UNREACHED
        .endif


        ;; Logic based on cc65's longbranch.mac, assuming it is optimal
        .if .match({target}, 0)

          ;; Address is literal number (seems like we could do math here?)
          f2_opbop *+5
          jmp target

        .elseif (.def(target) && .const((*-2)-(target)))

          ;; Distance is known, so BXX or JMP
          .if ((*-2)-(target)) >= 127
            f2_opbop *+5
            jmp target
          .else
            bop target
            ;; NOTE: Could warn here if `f2_force_longbranch`
          .endif

        .else

          ;; Distance unknown, so JMP if requested, else BXX
          .if f2_force_longbranch
            f2_opbop *+5
            jmp target
          .else
            ;; If assembly fails, switch from `GOTO` to `JUMP`
            bop target
          .endif
        .endif

        .undef f2_opbop
.endmacro

;;;Emit a comparison
.macro F2_CODEGEN_COMPARE cop, args
        cop args
.endmacro
.macro F2_VALIDATE_COMPARE_RHS op_str,arg1,arg2,arg3
        .if .paramcount > 3
          F2_ERR .sprintf("Unexpected arguments after comparison '%s'", op_str)
        .endif
        .if .tcount({arg2}) > 0 && !(.xmatch({arg2},X) || .xmatch({arg2},Y))
          F2_ERR .sprintf("Unexpected non-index register after comparison '%s'", op_str)
        .endif
.endmacro


;;; ----------------------------------------
;;; Comparison Ops (e.g. binary ops, flags)
;;; ----------------------------------------

;;; if expr followed by an OR
;;; > if BIF then BIT `stay`
;;; > if BIT then BIT `branch`
;;; if expr followed by an AND
;;; > if BIF then BIF `branch`
;;; > if BIT then BIF `stay`
;;; otherwise
;;; > if BIF then BIF `branch`
;;; > if BIT then BIT `branch`

;;; Given two a pair of branch ops (e.g. BCC, BCS), emit a branch depending on `@f2_sense_flag` and `@f2_negate_flag`
.macro F2_CODEGEN_BRANCH_WITH_FLAGS bop1, bop2
        .if @f2_negate_flag
          F2_CODEGEN_BRANCH_WITH_FLAGS2 bop2, bop1
        .else
          F2_CODEGEN_BRANCH_WITH_FLAGS2 bop1, bop2
        .endif
.endmacro
.macro F2_CODEGEN_BRANCH_WITH_FLAGS2 bop1, bop2
        ;; Look at negate flag, sense flag, and next token (and, or, none), generate code
        .if .tcount({f2_token_list}) = 0
          .if @f2_sense_flag
            F2_CODEGEN_BRANCH bop2, f2_branch_target, "branch_target"
          .else
            F2_CODEGEN_BRANCH bop1, f2_branch_target, "branch_target"
          .endif
        .elseif .xmatch({.left(1, {f2_token_list})}, OR)
          .if @f2_sense_flag
            F2_CODEGEN_BRANCH bop1, f2_stay_target, "stay_target"
          .else
            F2_CODEGEN_BRANCH bop1, f2_branch_target, "branch_target"
          .endif
        .elseif .xmatch({.left(1, {f2_token_list})}, AND)
          .if @f2_sense_flag
            F2_CODEGEN_BRANCH bop2, f2_branch_target, "branch_target"
          .else
            F2_CODEGEN_BRANCH bop2, f2_stay_target, "stay_target"
          .endif
        .else
          F2_ERR_UNEXPECTED_TOKEN
        .endif
.endmacro

;;; ----------------------------------------
;;; "IN" operator
;;; ----------------------------------------

.macro F2_CODEGEN_IN_LIST cop, list
        .local @skip

        ;; TODO: Look for symmetries to exploit to simplify this

        .if !(@f2_negate_flag)
          .if .tcount({f2_token_list}) = 0
            .if @f2_sense_flag
              ;; e.g. IF A IN #1, #2, #3
              F2_CODEGEN_IN_LIST2 cop, BEQ, @skip, "skip", BNE, f2_branch_target, "branch_target", list
            .else
              ;; e.g. WHILE A IN #1, #2, #3
              F2_CODEGEN_IN_LIST2 cop, BEQ, f2_branch_target, "branch_target", BEQ, f2_branch_target, "branch_target", list
            .endif
          .elseif .xmatch({.left(1, {f2_token_list})}, AND)
            .if @f2_sense_flag
              ;; e.g. IF A IN #1, #2, #3 AND CS
              F2_CODEGEN_IN_LIST2 cop, BEQ, @skip, "skip", BNE, f2_branch_target, "branch_target", list
            .else
              ;; e.g. WHILE A IN #1, #2, #3 AND CS
              F2_CODEGEN_IN_LIST2 cop, BEQ, @skip, "skip", BNE, f2_stay_target, "stay_target", list
            .endif
          .elseif .xmatch({.left(1, {f2_token_list})}, OR)
            .if @f2_sense_flag
              ;; e.g. IF A IN #1, #2, #3 OR CS
              F2_CODEGEN_IN_LIST2 cop, BEQ, f2_stay_target, "stay_target", BEQ, f2_stay_target, "stay_target", list
            .else
              ;; e.g. WHILE A IN #1, #2, #3 OR CS
              F2_CODEGEN_IN_LIST2 cop, BEQ, f2_branch_target, "branch_target", BEQ, f2_branch_target, "branch_target", list
            .endif
          .else
            F2_ERR_UNEXPECTED_TOKEN
          .endif
        .else
          .if .tcount({f2_token_list}) = 0
            .if @f2_sense_flag
              ;; e.g. IF NOT A IN #1, #2, #3
              F2_CODEGEN_IN_LIST2 cop, BEQ, f2_branch_target, "branch_target", BEQ, f2_branch_target, "branch_target", list
            .else
              ;; e.g. WHILE NOT A IN #1, #2, #3
              F2_CODEGEN_IN_LIST2 cop, BEQ, f2_stay_target, "stay_target", BNE, f2_branch_target, "branch_target", list
            .endif
          .elseif .xmatch({.left(1, {f2_token_list})}, AND)
            .if @f2_sense_flag
              ;; e.g. IF NOT A IN #1, #2, #3 AND CS
              F2_CODEGEN_IN_LIST2 cop, BEQ, f2_branch_target, "branch_target", BEQ, f2_branch_target, "branch_target", list
            .else
              ;; e.g. WHILE NOT A IN #1, #2, #3 AND CS
              F2_CODEGEN_IN_LIST2 cop, BEQ, f2_stay_target, "stay_target", BEQ, f2_stay_target, "stay_target", list
            .endif
          .elseif .xmatch({.left(1, {f2_token_list})}, OR)
            .if @f2_sense_flag
              ;; e.g. IF NOT A IN #1, #2, #3 OR CS
              F2_CODEGEN_IN_LIST2 cop, BEQ, @skip, "skip", BNE, f2_stay_target, "stay_target", list
            .else
              ;; e.g. WHILE NOT A IN #1, #2, #3 OR CS
              F2_CODEGEN_IN_LIST2 cop, BEQ, @skip, "skip", BNE, f2_branch_target, "branch_target", list
            .endif
          .endif
        .endif

        @skip := *
        .refto @skip
.endmacro
.macro F2_CODEGEN_IN_LIST2 cop, bop1, target1, target1_name, bop2, target2, target2_name, p1, p2, p3, p4, p5, p6, p7, p8, p9
        .ifnblank p2
          F2_CODEGEN_COMPARE cop, p1
          F2_CODEGEN_BRANCH bop1, target1, target1_name
          F2_CODEGEN_IN_LIST2 cop, bop1, target1, target1_name, bop2, target2, target2_name, p2, p3, p4, p5, p6, p7, p8, p9
        .else
          F2_CODEGEN_COMPARE cop, p1
          F2_CODEGEN_BRANCH bop2, target2, target2_name
        .endif
.endmacro

;;; ----------------------------------------
;;; "BETWEEN" operator
;;; ----------------------------------------

.macro F2_CODEGEN_BETWEEN cop, lo, hi, op_str
        .local @skip

        .if ! _is_immediate {lo}
          F2_ERR .sprintf("Expected immediate 1st argument for '%s'", op_str)
        .elseif ! _is_immediate {hi}
          F2_ERR .sprintf("Expected immediate 2nd argument for '%s'", op_str)
        .endif

        ;; TODO: Look for symmetries to exploit to simplify this

        .if !(@f2_negate_flag)
          .if .tcount({f2_token_list}) = 0
            .if @f2_sense_flag
              ;; e.g. IF A BETWEEN #1, #9
              F2_CODEGEN_BETWEEN2 cop, {lo}, {hi}, BCC, f2_branch_target, "branch_target", BCS, f2_branch_target, "branch_target"
            .else
              ;; e.g. WHILE A BETWEEN #1, #9
              F2_CODEGEN_BETWEEN2 cop, {lo}, {hi}, BCC, f2_stay_target, "stay_target", BCC, f2_branch_target, "branch_target"
            .endif
          .elseif .xmatch({.left(1, {f2_token_list})}, AND)
            .if @f2_sense_flag
              ;; e.g. IF A BETWEEN #1, #9 AND CS
              F2_CODEGEN_BETWEEN2 cop, {lo}, {hi}, BCC, f2_branch_target, "branch_target", BCS, f2_branch_target, "branch_target"
            .else
              ;; e.g. WHILE A BETWEEN #1, #9 AND CS
              F2_CODEGEN_BETWEEN2 cop, {lo}, {hi}, BCC, f2_stay_target, "stay_target", BCC, f2_branch_target, "branch_target"
            .endif
          .elseif .xmatch({.left(1, {f2_token_list})}, OR)
            .if @f2_sense_flag
              ;; e.g. IF A BETWEEN #1, #9 OR CS
              F2_CODEGEN_BETWEEN2 cop, {lo}, {hi}, BCC, @skip, "skip", BCC, f2_stay_target, "stay_target"
            .else
              ;; e.g. WHILE A BETWEEN #1, #9 OR CS
              F2_CODEGEN_BETWEEN2 cop, {lo}, {hi}, BCC, @skip, "skip", BCC, f2_branch_target, "branch_target"
            .endif
          .else
            F2_ERR_UNEXPECTED_TOKEN
          .endif
        .else
          .if .tcount({f2_token_list}) = 0
            .if @f2_sense_flag
              ;; e.g. IF NOT A BETWEEN #1, #9
              F2_CODEGEN_BETWEEN2 cop, {lo}, {hi}, BCC, f2_stay_target, "stay_target", BCC, f2_branch_target, "branch_target"
            .else
              ;; e.g. WHILE NOT A BETWEEN #1, #9
              F2_CODEGEN_BETWEEN2 cop, {lo}, {hi}, BCC, f2_branch_target, "branch_target", BCS, f2_branch_target, "branch_target"
            .endif
          .elseif .xmatch({.left(1, {f2_token_list})}, AND)
            .if @f2_sense_flag
              ;; e.g. IF NOT A BETWEEN #1, #9 AND CS
              F2_CODEGEN_BETWEEN2 cop, {lo}, {hi}, BCC, @skip, "skip", BCC, f2_branch_target, "branch_target"
            .else
              ;; e.g. WHILE NOT A BETWEEN #1, #9 AND CS
              F2_CODEGEN_BETWEEN2 cop, {lo}, {hi}, BCC, @skip, "skip", BCC, f2_stay_target, "stay_target"
            .endif
          .elseif .xmatch({.left(1, {f2_token_list})}, OR)
            .if @f2_sense_flag
              ;; e.g. IF NOT A BETWEEN #1, #9 OR CS
              F2_CODEGEN_BETWEEN2 cop, {lo}, {hi}, BCC, f2_stay_target, "stay_target", BCC, f2_branch_target, "branch_target"
            .else
              ;; e.g. WHILE NOT A BETWEEN #1, #9 OR CS
              F2_CODEGEN_BETWEEN2 cop, {lo}, {hi}, BCC, f2_branch_target, "branch_target", BCS, f2_branch_target, "branch_target"
            .endif
          .endif
        .endif

        @skip := *
        .refto @skip
.endmacro
.macro F2_CODEGEN_BETWEEN2 cop, lo, hi, bop1, target1, target1_name, bop2, target2, target2_name
        F2_CODEGEN_COMPARE cop, {lo}
        F2_CODEGEN_BRANCH bop1, target1, target1_name
        F2_CODEGEN_COMPARE cop, {hi+1}
        F2_CODEGEN_BRANCH bop2, target2, targe2_name
.endmacro

;;; --------------------------------------------------
;;; Parsing
;;; --------------------------------------------------

.define _f2_butfirst(arg) .mid(1, 9999, {arg})

.define _f2_is_type(arg) .xmatch({arg}, u8) || .xmatch({arg}, u16) || .xmatch({arg}, s16) || .xmatch({arg}, u24)
.define _f2_is_register(arg) .xmatch({arg}, A) || .xmatch({arg}, X) || .xmatch({arg}, Y)
.define _f2_is_flag_test(arg) .xmatch({arg}, CC) || .xmatch({arg}, CS) || .xmatch({arg}, NC) || .xmatch({arg}, NS) || .xmatch({arg}, ZC) || .xmatch({arg}, ZS) || .xmatch({arg}, VC) || .xmatch({arg}, VS)
.define _f2_is_unary_op(arg) .xmatch({arg}, NOT)

;;; A condition must start with a type, register, flag test, or unary operator
.define _f2_is_cond_start(arg) ( _f2_is_type {arg} || _f2_is_register {arg} ||  _f2_is_flag_test {arg} ||  _f2_is_unary_op {arg} )

;;; Consume a single token from `f2_token_list`
.macro F2_PARSE_CONSUME
        .define f2_tmp _f2_butfirst {f2_token_list}
        .undef f2_token_list
        .define f2_token_list f2_tmp
        .undef f2_tmp
.endmacro

;;; Parse `f2_token_list` up to a comparison operator (=, <>, <, <=, >, >=); defines `f2_lhs` (caller must .undef it)
.macro F2_PARSE_TO_COMP_OP
        .local @op_index
        @op_index .set -1
        .repeat .tcount({f2_token_list}), tindex
          .if @op_index = -1
            F2_CHECK_BAD_PREFIX_OP_AT tindex
            .define f2_tok .mid(tindex, 1, {f2_token_list})
            .if .xmatch({f2_tok}, = ) || \
                .xmatch({f2_tok}, <>) || \
                .xmatch({f2_tok}, < ) || \
                .xmatch({f2_tok}, <=) || \
                .xmatch({f2_tok}, > ) || \
                .xmatch({f2_tok}, >=)
              @op_index .set tindex
            .endif
            .undef f2_tok
          .endif
        .endrepeat
        .if @op_index = -1
          @op_index .set .tcount({f2_token_list})
        .endif

        .define f2_tmp f2_token_list
        .undef f2_token_list
        .define f2_lhs .left(@op_index, {f2_tmp})
        .define f2_token_list .mid(@op_index, 9999, {f2_tmp})
        .undef f2_tmp
.endmacro

;;; Validates that the passed token is not a numeric literal or
;;; constant identifier, indicating that a # was likely missed.
.macro F2_CHECK_NONIMM tokens, message
        .define token .left(1, {tokens})
        .if .match({token}, 1234)
          F2_ERR .concat("Numeric literal ", message, .sprintf("; did you mean '#%d'?", token))
        .elseif .match({token}, kDummyConstant)
          .if .strat(.string(token), 0) = 'k' && .strat(.string(token), 1) >= 'A' && .strat(.string(token), 1) <= 'Z'
             F2_ERR .concat("Constant ", message, .sprintf("; did you mean '#%s'?", .string(token)))
          .endif
        .elseif .match({token}, ::)
          .undefine token
          .define token .mid(1, 1, {tokens})
          .if .strat(.string(token), 0) = 'k' && .strat(.string(token), 1) >= 'A' && .strat(.string(token), 1) <= 'Z'
             F2_ERR .concat("Constant ", message, .sprintf("; did you mean '#::%s'?", .string(token)))
          .endif
        .endif
        .undef token
.endmacro

;;; Watch for ++ or -- in `f2_token_list` as these are silently valid expressions in ca65
.macro F2_CHECK_BAD_PREFIX_OP_AT index
        .if .xmatch({.mid(index, 2, {f2_token_list})}, {++})
          F2_ERR "Unexpected '++' (only supported at start of typed comparison)"
        .elseif .xmatch({.mid(index, 2, {f2_token_list})}, {--})
          F2_ERR "Unexpected '--' (only supported at start of typed comparison)"
        .endif
.endmacro

;;; Parse `f2_token_list` up to an "AND" or an "OR"; defines `f2_rhs` (caller must .undef it)
.macro F2_PARSE_TO_LOGICAL_OP
        .local @op_index
        @op_index .set -1
        .repeat .tcount({f2_token_list}), tindex
          .if @op_index = -1
            F2_CHECK_BAD_PREFIX_OP_AT tindex
            .define f2_tok .mid(tindex, 1, {f2_token_list})
            .if .xmatch({f2_tok}, AND) || .xmatch({f2_tok}, OR)
              @op_index .set tindex
            .endif
            .undef f2_tok
          .endif
        .endrepeat
        .if @op_index = -1
          @op_index .set .tcount({f2_token_list})
        .endif

        .define f2_tmp f2_token_list
        .undef f2_token_list
        .define f2_rhs .left(@op_index, {f2_tmp})
        .define f2_token_list .mid(@op_index, 9999, {f2_tmp})
        .undef f2_tmp
.endmacro

;;; Parse passed args up to a ","; defines `f2_first` and `f2_second` (caller must .undef them)
.macro F2_PARSE_PAIR op_str, param1,param2,p3,p4,p5,p6,p7,p8,p9
        .if .paramcount <> 3
          F2_ERR_EXPECTED .sprintf("two arguments for '%s'", op_str)
        .endif
        .define f2_first param1
        .define f2_second param2
.endmacro

;;; Parse a type-based binary operation, e.g. `u16 var1 < var2`
.macro F2_PARSE_AND_GEN_TYPECOMP
        ;; Parse type
        .define f2_type .left(1, {f2_token_list})
        .if !_f2_is_type {f2_type}
          F2_ERR_UNREACHED
        .endif
        F2_PARSE_CONSUME

        ;; Optional prefix operator (++/--)
        .define f2_prefix_op
        .if .xmatch({.left(2, {f2_token_list})}, ++)
          .undef f2_prefix_op
          .define f2_prefix_op ++
          F2_PARSE_CONSUME
          F2_PARSE_CONSUME
        .elseif .xmatch({.left(2, {f2_token_list})}, --)
          .undef f2_prefix_op
          .define f2_prefix_op --
          F2_PARSE_CONSUME
          F2_PARSE_CONSUME
        .endif

        ;; Parse LHS to the binary operator (=, <>, <, <=, >, >=)
        .if .tcount({f2_token_list}) = 0
          F2_ERR_EXPECTED .sprintf("argument(s) after type '%s'", .string(f2_type))
        .endif
        F2_PARSE_TO_COMP_OP     ; .defines `f2_lhs`

        ;; Parse the operator
        .if .tcount({f2_token_list}) = 0
          F2_ERR_EXPECTED "operator (=, <>, <, <=, >, >=)"
        .endif
        .define f2_op .left(1, {f2_token_list})
        .if .xmatch({f2_op}, =)
          .define f2_op_str "="
        .elseif .xmatch({f2_op}, <>)
          .define f2_op_str "<>"
        .elseif .xmatch({f2_op}, <)
          .define f2_op_str "<"
        .elseif .xmatch({f2_op}, >=)
          .define f2_op_str ">="
        .elseif .xmatch({f2_op}, >)
          .define f2_op_str ">"
        .elseif .xmatch({f2_op}, <=)
          .define f2_op_str "<="
        .else
          F2_ERR_UNREACHED
        .endif

        F2_PARSE_CONSUME

        ;; Parse the RHS expression
        .if .tcount({f2_token_list}) = 0
          F2_ERR_EXPECTED .sprintf("argument(s) after operator '%s'", f2_op_str)
        .endif
        F2_PARSE_TO_LOGICAL_OP  ; .defines `f2_rhs`

        F2_CHECK_NONIMM {f2_rhs}, .sprintf("in '%s' comparison", f2_op_str)

        F2_VALIDATE_COMPARE_RHS f2_op_str, f2_rhs

        ;; Code generation
        .if .xmatch({f2_prefix_op}, {++}) || .xmatch({f2_prefix_op}, {--})
          F2_CODEGEN_INCDEC f2_type, f2_prefix_op, f2_lhs
        .endif

        ;; If possible, convert RHS to #0 since we special case that.
        .if _is_immediate {f2_rhs}
          .if .const(_immediate_value {f2_rhs}) && (_immediate_value {f2_rhs}) = 0
            .undef f2_rhs
            .define f2_rhs #0
          .endif
        .endif

        .if .xmatch({f2_type}, u16)
          .if (_is_indirect_indexed {f2_lhs}) || (_is_indirect_indexed {f2_rhs})
            F2_ERR "indirect indexed not supported with u16"
          .endif

          .if .xmatch({f2_op}, =) && .xmatch({f2_rhs}, #0)
            _op_lo  lda, {f2_lhs}
            _op_hi  ora, {f2_lhs}
            F2_CODEGEN_BRANCH_WITH_FLAGS BEQ, BNE
          .elseif .xmatch({f2_op}, <>) && .xmatch({f2_rhs}, #0)
            _op_lo  lda, {f2_lhs}
            _op_hi  ora, {f2_lhs}
            F2_CODEGEN_BRANCH_WITH_FLAGS BNE, BEQ
          .elseif .xmatch({f2_op}, =)
            F2_EMIT ecmp16 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BEQ, BNE
          .elseif .xmatch({f2_op}, <>)
            F2_EMIT ecmp16 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BNE, BEQ
          .elseif .xmatch({f2_op}, <)
            F2_EMIT ucmp16 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BCC, BCS
          .elseif .xmatch({f2_op}, >)
            F2_EMIT ucmp16 f2_rhs, f2_lhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BCC, BCS
          .elseif .xmatch({f2_op}, >=)
            F2_EMIT ucmp16 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BCS, BCC
          .elseif .xmatch({f2_op}, <=)
            F2_EMIT ucmp16 f2_rhs, f2_lhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BCS, BCC
          .else
            F2_ERR_UNREACHED
          .endif
        .elseif .xmatch({f2_type}, s16)
          .if (_is_indirect_indexed {f2_lhs}) || (_is_indirect_indexed {f2_rhs})
            F2_ERR "indirect indexed not supported with s16"
          .endif

          .if .xmatch({f2_op}, =) && .xmatch({f2_rhs}, #0)
            _op_lo  lda, {f2_lhs}
            _op_hi  ora, {f2_lhs}
            F2_CODEGEN_BRANCH_WITH_FLAGS BEQ, BNE
          .elseif .xmatch({f2_op}, <>) && .xmatch({f2_rhs}, #0)
            _op_lo  lda, {f2_lhs}
            _op_hi  ora, {f2_lhs}
            F2_CODEGEN_BRANCH_WITH_FLAGS BNE, BEQ
          .elseif .xmatch({f2_op}, =)
            F2_EMIT ecmp16 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BEQ, BNE
          .elseif .xmatch({f2_op}, <>)
            F2_EMIT ecmp16 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BNE, BEQ
          .elseif .xmatch({f2_op}, <)
            F2_EMIT scmp16 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BMI, BPL
          .elseif .xmatch({f2_op}, >)
            F2_EMIT scmp16 f2_rhs, f2_lhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BMI, BPL
          .elseif .xmatch({f2_op}, >=)
            F2_EMIT scmp16 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BPL, BMI
          .elseif .xmatch({f2_op}, <=)
            F2_EMIT scmp16 f2_rhs, f2_lhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BPL, BMI
          .else
            F2_ERR_UNREACHED
          .endif
        .elseif .xmatch({f2_type}, u8)
          .if .xmatch({f2_op}, =) && .xmatch({f2_rhs}, #0)
            F2_EMIT lda f2_lhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BEQ, BNE
          .elseif .xmatch({f2_op}, <>) && .xmatch({f2_rhs}, #0)
            F2_EMIT lda f2_lhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BNE, BEQ
          .elseif .xmatch({f2_op}, <>) && .xmatch({f2_rhs}, #0)
            F2_EMIT lda f2_lhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BNE, BEQ
          .elseif .xmatch({f2_op}, =)
            F2_EMIT ucmp8 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BEQ, BNE
          .elseif .xmatch({f2_op}, <>)
            F2_EMIT ucmp8 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BNE, BEQ
          .elseif .xmatch({f2_op}, <)
            F2_EMIT ucmp8 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BCC, BCS
          .elseif .xmatch({f2_op}, >)
            F2_EMIT ucmp8 f2_rhs, f2_lhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BCC, BCS
          .elseif .xmatch({f2_op}, >=)
            F2_EMIT ucmp8 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BCS, BCC
          .elseif .xmatch({f2_op}, <=)
            F2_EMIT ucmp8 f2_rhs, f2_lhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BCS, BCC
          .else
            F2_ERR_UNREACHED
          .endif
        .elseif .xmatch({f2_type}, u24)
          .if (_is_indirect_indexed {f2_lhs}) || (_is_indirect_indexed {f2_rhs})
            F2_ERR "indirect indexed not supported with u24"
          .endif

          .if .xmatch({f2_op}, =)
            F2_EMIT ecmp24 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BEQ, BNE
          .elseif .xmatch({f2_op}, <>)
            F2_EMIT ecmp24 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BNE, BEQ
          .elseif .xmatch({f2_op}, <)
            F2_EMIT ucmp24 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BCC, BCS
          .elseif .xmatch({f2_op}, >)
            F2_EMIT ucmp24 f2_rhs, f2_lhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BCC, BCS
          .elseif .xmatch({f2_op}, >=)
            F2_EMIT ucmp24 f2_lhs, f2_rhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BCS, BCC
          .elseif .xmatch({f2_op}, <=)
            F2_EMIT ucmp24 f2_rhs, f2_lhs
            F2_CODEGEN_BRANCH_WITH_FLAGS BCS, BCC
          .else
            F2_ERR_UNREACHED
          .endif
        .else
          F2_ERR_UNREACHED
        .endif

        .undef f2_type
        .undef f2_prefix_op
        .undef f2_lhs
        .undef f2_op
        .undef f2_op_str
        .undef f2_rhs
.endmacro

;;; Parse a relational expression / binary operation (e.g. `A = #7`)
.macro F2_PARSE_AND_GEN_REGCOMP
        ;; Parse LHS to the operator
        .define f2_lhs .left(1, {f2_token_list})
        .if !_f2_is_register {f2_lhs}
          F2_ERR_UNREACHED
        .endif
        F2_PARSE_CONSUME

        ;; Parse the operator
        .if .tcount({f2_token_list}) = 0
          F2_ERR_EXPECTED "operator (=, <>, <, >=, IN, BETWEEN)"
        .endif
        .define f2_op .left(1, {f2_token_list})
        .if .xmatch({f2_op}, =)
          .define f2_op_str "="
        .elseif .xmatch({f2_op}, <>)
          .define f2_op_str "<>"
        .elseif .xmatch({f2_op}, <)
          .define f2_op_str "<"
        .elseif .xmatch({f2_op}, >=)
          .define f2_op_str ">="
        .elseif .xmatch({f2_op}, IN)
          .define f2_op_str "IN"
        .elseif .xmatch({f2_op}, NOT_IN)
          .define f2_op_str "NOT_IN"
        .elseif .xmatch({f2_op}, BETWEEN)
          .define f2_op_str "BETWEEN"
        .elseif .xmatch({f2_op}, NOT_BETWEEN)
          .define f2_op_str "NOT_BETWEEN"
        .elseif .xmatch({f2_op}, >)
          F2_ERR "Greater-than operator ('>') not supported"
        .elseif .xmatch({f2_op}, <=)
          F2_ERR "Less-than-or-equal operator ('<=') not supported"
        .else
          F2_ERR_UNREACHED
        .endif

        F2_PARSE_CONSUME

        ;; Parse the RHS expression
        .if .tcount({f2_token_list}) = 0
          F2_ERR_EXPECTED .sprintf("argument(s) after '%s'", f2_op_str)
        .endif
        F2_PARSE_TO_LOGICAL_OP  ; .defines `f2_rhs`

        F2_CHECK_NONIMM {f2_rhs}, .sprintf("in '%s' comparison", f2_op_str)

        ;; Code generation
        .if .xmatch({f2_op}, IN)
          .if .xmatch({f2_lhs}, A)
            F2_CODEGEN_IN_LIST CMP, {f2_rhs}
          .elseif .xmatch({f2_lhs}, X)
            F2_CODEGEN_IN_LIST CPX, {f2_rhs}
          .elseif .xmatch({f2_lhs}, Y)
            F2_CODEGEN_IN_LIST CPY, {f2_rhs}
          .else
            F2_ERR_UNREACHED
          .endif

        .elseif .xmatch({f2_op}, NOT_IN)
          @f2_negate_flag .set !(@f2_negate_flag)
          .if .xmatch({f2_lhs}, A)
            F2_CODEGEN_IN_LIST CMP, {f2_rhs}
          .elseif .xmatch({f2_lhs}, X)
            F2_CODEGEN_IN_LIST CPX, {f2_rhs}
          .elseif .xmatch({f2_lhs}, Y)
            F2_CODEGEN_IN_LIST CPY, {f2_rhs}
          .else
            F2_ERR_UNREACHED
          .endif
          @f2_negate_flag .set !(@f2_negate_flag)

        .elseif .xmatch({f2_op}, BETWEEN)
          F2_PARSE_PAIR f2_op_str, f2_rhs ; .defines `f2_first` and `f2_second`

          .if .xmatch({f2_lhs}, A)
            F2_CODEGEN_BETWEEN CMP, {f2_first}, {f2_second}, f2_op_str
          .elseif .xmatch({f2_lhs}, X)
            F2_CODEGEN_BETWEEN CPX, {f2_first}, {f2_second}, f2_op_str
          .elseif .xmatch({f2_lhs}, Y)
            F2_CODEGEN_BETWEEN CPY, {f2_first}, {f2_second}, f2_op_str
          .else
            F2_ERR_UNREACHED
          .endif

          .undef f2_first
          .undef f2_second

        .elseif .xmatch({f2_op}, NOT_BETWEEN)
          F2_PARSE_PAIR f2_op_str, f2_rhs ; .defines `f2_first` and `f2_second`

          @f2_negate_flag .set !(@f2_negate_flag)
          .if .xmatch({f2_lhs}, A)
            F2_CODEGEN_BETWEEN CMP, {f2_first}, {f2_second}, f2_op_str
          .elseif .xmatch({f2_lhs}, X)
            F2_CODEGEN_BETWEEN CPX, {f2_first}, {f2_second}, f2_op_str
          .elseif .xmatch({f2_lhs}, Y)
            F2_CODEGEN_BETWEEN CPY, {f2_first}, {f2_second}, f2_op_str
          .else
            F2_ERR_UNREACHED
          .endif
          @f2_negate_flag .set !(@f2_negate_flag)

          .undef f2_first
          .undef f2_second

        .else
          ;; binary operator

          F2_VALIDATE_COMPARE_RHS f2_op_str, f2_rhs

          ;; Code generation
          .if .xmatch({f2_lhs}, A)
            F2_CODEGEN_COMPARE CMP, {f2_rhs}
          .elseif .xmatch({f2_lhs}, X)
            F2_CODEGEN_COMPARE CPX, {f2_rhs}
          .elseif .xmatch({f2_lhs}, Y)
            F2_CODEGEN_COMPARE CPY, {f2_rhs}
          .else
            F2_ERR_UNREACHED
          .endif

          ;; Code generation - branches
          .if .xmatch({f2_op}, =)
            F2_CODEGEN_BRANCH_WITH_FLAGS BEQ, BNE
          .elseif .xmatch({f2_op}, <>)
            F2_CODEGEN_BRANCH_WITH_FLAGS BNE, BEQ
          .elseif .xmatch({f2_op}, <)
            F2_CODEGEN_BRANCH_WITH_FLAGS BCC, BCS
          .elseif .xmatch({f2_op}, >=)
            F2_CODEGEN_BRANCH_WITH_FLAGS BCS, BCC
          .else
            F2_ERR_UNREACHED
          .endif
        .endif

        .undef f2_lhs
        .undef f2_op
        .undef f2_op_str
        .undef f2_rhs
.endmacro

;;; Parse a unary test (e.g. CS, NC, ...)
.macro F2_PARSE_AND_GEN_FLAG_TEST
        ;; Parse the operator
        .define f2_flag_test .left(1, {f2_token_list})
        F2_PARSE_CONSUME

        ;; Code generation
        .if .xmatch({f2_flag_test}, ZS)
          F2_CODEGEN_BRANCH_WITH_FLAGS BEQ, BNE
        .elseif .xmatch({f2_flag_test}, ZC)
          F2_CODEGEN_BRANCH_WITH_FLAGS BNE, BEQ
        .elseif .xmatch({f2_flag_test}, NS)
          F2_CODEGEN_BRANCH_WITH_FLAGS BMI, BPL
        .elseif .xmatch({f2_flag_test}, NC)
          F2_CODEGEN_BRANCH_WITH_FLAGS BPL, BMI
        .elseif .xmatch({f2_flag_test}, CS)
          F2_CODEGEN_BRANCH_WITH_FLAGS BCS, BCC
        .elseif .xmatch({f2_flag_test}, CC)
          F2_CODEGEN_BRANCH_WITH_FLAGS BCC, BCS
        .elseif .xmatch({f2_flag_test}, VS)
          F2_CODEGEN_BRANCH_WITH_FLAGS BVS, BVC
        .elseif .xmatch({f2_flag_test}, VC)
          F2_CODEGEN_BRANCH_WITH_FLAGS BVC, BVS
        .else
          F2_ERR_UNREACHED
        .endif

        .undef f2_flag_test
.endmacro

;;; Parse a boolean expression
.macro F2_PARSE_AND_GEN_BEXPR
        .define f2_tok .left(1, {f2_token_list})
        .if .xmatch({f2_tok}, NOT)
          .undef f2_tok

          ;; NOT - toggle the invert flag, recurse
          F2_PARSE_CONSUME
          @f2_negate_flag .set !(@f2_negate_flag)
          F2_PARSE_AND_GEN_BEXPR

        .elseif _f2_is_type {f2_tok}
          .undef f2_tok

          ;; type - start of a type-based binary operation (e.g. `u16 var1 < var2`)
          F2_PARSE_AND_GEN_TYPECOMP

        .elseif _f2_is_register {f2_tok}
          .undef f2_tok

          ;; register - start of a relational expression (comparison)
          F2_PARSE_AND_GEN_REGCOMP

        .elseif _f2_is_flag_test {f2_tok}
          .undef f2_tok

          ;; flag test
          F2_PARSE_AND_GEN_FLAG_TEST

        .else
          .undef f2_tok
          F2_ERR_EXPECTED "boolean expression"
        .endif
.endmacro

;;; Parse a compound boolean expression (joined by AND/OR)
.macro F2_PARSE_AND_GEN_BEXPR_LOOP
        @f2_negate_flag .set 0
        F2_PARSE_AND_GEN_BEXPR

        .if .tcount({f2_token_list}) = 0
          .exitmacro
        .endif

        .if .xmatch({.left(1, {f2_token_list})}, AND)
          F2_PARSE_CONSUME
          F2_PARSE_AND_GEN_BEXPR_LOOP
        .elseif .xmatch({.left(1, {f2_token_list})}, OR)
          F2_PARSE_CONSUME
          F2_PARSE_AND_GEN_BEXPR_LOOP
        .else
          F2_ERR_UNEXPECTED_TOKEN
        .endif
.endmacro

;;; Parse `f2_token_list` and emit any leading statements until a condition
;;; is found.
.macro F2_PARSE_AND_GEN_STATEMENTS
        .define f2_tok .left(1, {f2_token_list})
        .if _f2_is_cond_start {f2_tok}
          ;; start of condition (flag test, register, or type)
          .undef f2_tok
          .exitmacro
        .endif
        .undef f2_tok

        ;; If it is not the start of a condition, then (per grammar)
        ;; it must be a statement. Parse until the end-of-statement
        ;; delimiter (':').
        .local @op_index
        @op_index .set -1
        .repeat .tcount({f2_token_list}), tindex
          .if @op_index = -1
            .if .xmatch({.mid(tindex, 1, {f2_token_list})}, {:})
              @op_index .set tindex
            .endif
          .endif
        .endrepeat
        .if @op_index = -1
          .undef f2_token_list
          .define f2_token_list ; empty for correct error logging
          F2_ERR_EXPECTED "end-of-statement (':'); did you forget a type prefix ('u8', etc)?"
        .endif
        .if @op_index = .tcount({f2_token_list}) - 1
          .undef f2_token_list
          .define f2_token_list ; empty for correct error logging
          F2_ERR_EXPECTED "condition after end-of-statement (':')"
        .endif

        ;; Code generation (just emit the statement)
        .left(@op_index, {f2_token_list})

        ;; Consume and recurse
        .define f2_tmp f2_token_list
        .undef f2_token_list
        .define f2_token_list .mid(@op_index + 1, 9999, {f2_tmp})
        .undef f2_tmp
        F2_PARSE_AND_GEN_STATEMENTS
.endmacro

;;; Parse a condition
.macro F2_PARSE_AND_GEN_COND sense, stay_target, branch_target, token_list
        .ifblank token_list
          F2_ERR "Empty expression"
        .endif

        .define f2_token_list token_list
        @f2_sense_flag .set sense
        .define f2_stay_target stay_target
        .define f2_branch_target branch_target

        ;; Condition may be preceded by statements
        F2_PARSE_AND_GEN_STATEMENTS

        F2_PARSE_AND_GEN_BEXPR_LOOP
        .undef f2_token_list
        .undef f2_stay_target
        .undef f2_branch_target
.endmacro

;;; Squash comma-delimited macro parameters into a single parameter containing commas
;;; Defines `f2_params`; caller must .undef it
.macro F2_PARSE_SQUASH_PARAMS p1,p2,p3,p4,p5,p6,p7,p8,p9
        .if     !.blank({p9})
          .define f2_params p1,p2,p3,p4,p5,p6,p7,p8,p9
        .elseif !.blank({p8})
          .define f2_params p1,p2,p3,p4,p5,p6,p7,p8
        .elseif !.blank({p7})
          .define f2_params p1,p2,p3,p4,p5,p6,p7
        .elseif !.blank({p6})
          .define f2_params p1,p2,p3,p4,p5,p6
        .elseif !.blank({p5})
          .define f2_params p1,p2,p3,p4,p5
        .elseif !.blank({p4})
          .define f2_params p1,p2,p3,p4
        .elseif !.blank({p3})
          .define f2_params p1,p2,p3
        .elseif !.blank({p2})
          .define f2_params p1,p2
        .elseif !.blank({p1})
          .define f2_params p1
        .else
          .define f2_params
        .endif
.endmacro

;;; ============================================================
;;; Code Generation
;;; ============================================================

;;; NB: This glues together statement logic (below) with expression
;;; parsing and code generation (above).

;;; Parse expression and generate code with "branch if true" semantics
.macro F2_PARSE_AND_GEN_BIT target,expr
        .local @stay

        F2_PARSE_AND_GEN_COND ::F2_SENSE_BIT, @stay, target, {expr}

        @stay := *
        .refto @stay
.endmacro

;;; Parse expression and generate code with "branch if false" semantics
.macro F2_PARSE_AND_GEN_BIF target,expr
        .local @stay

        F2_PARSE_AND_GEN_COND ::F2_SENSE_BIF, @stay, target, {expr}

        @stay := *
        .refto @stay
.endmacro

;;; ============================================================
;;; IF / ELSE_IF / ELSE / END_IF
;;; ============================================================
;;;
;;; Usage:
;;;     IF <condition> GOTO <label>
;;;     IF <condition> JUMP <label>
;;;
;;;     IF <condition>
;;;     ...
;;;     ELSE <condition> ; optional
;;;     ...
;;;     ELSE ; optional
;;;     ...
;;;     END_IF
;;;
;;; Macros:
;;;     IF
;;;     ELSE_IF
;;;     ELSE
;;;     END_IF

;;; A numeric variable for the current nesting depth of control flow
;;; structures. Incremented when entering a structure, decremented
;;; when leaving.
.define __flow_branch_depth__ ::__branch_depth__

;;; A numeric variable for the "Nth" control flow structure (if,
;;; do/while, etc) at depth D. Used to mint various identifiers unique
;;; to each, without using scopes. Incremented when entering a
;;; structure.
.define __flow_branch_count_at_depth__ ::.ident(.sprintf("__flow_branch_cad_%d__", __flow_branch_depth__))

;;; Produce a unique identifier within this control flow structure.
;;; Usage: `__flow_branch_ident__ {"else"}`
.define __flow_branch_ident__(prefix) ::.ident(.sprintf("__flow_branch_id_%s_%d_%d__", prefix, __flow_branch_depth__, __flow_branch_count_at_depth__))

;;; Produce unique identifiers for the end of each block
.define __flow_branch_ident_counter__ __flow_branch_ident__ {"counter"}
.define __flow_branch_ident_block__ __flow_branch_ident__ {.sprintf("eob%d", __flow_branch_ident_counter__)}

;;; Searches `f2_params` for `GOTO` (etc); defines `f2_shortcut_op` and `f2_shortcut_rhs` (caller must .undef them)
.macro F2_FIND_SHORTCUT
        .define f2_shortcut_op
        .define f2_shortcut_rhs

        ;; Do a iterative pass without token list manipulation to look
        ;; for a shortcut token; this reduces build time.
        .local @op_index
        @op_index .set -1
        .repeat .tcount({f2_params}), tindex
          .if @op_index = -1
            .define f2_tok .mid(tindex, 1, {f2_params})
            .if .xmatch({f2_tok}, GOTO    ) || \
                .xmatch({f2_tok}, JUMP    ) || \
                .xmatch({f2_tok}, REDO    ) || \
                .xmatch({f2_tok}, CONTINUE) || \
                .xmatch({f2_tok}, BREAK   ) || \
                .xmatch({f2_tok}, THEN    ) || \
                .xmatch({f2_tok}, RETURN  )
              @op_index .set tindex
            .endif
            .undef f2_tok
          .endif
        .endrepeat
        .if @op_index = -1
          .exitmacro
        .endif

        ;; Leave `f2_params` as prefix, define `f2_shortcut_op` and `f2_shortcut_rhs`
        .define f2_tmp f2_params
        .undef f2_params
        .define f2_params .left(@op_index, {f2_tmp})

        .undef f2_shortcut_op
        .define f2_shortcut_op .mid(@op_index, 1, {f2_tmp})

        .undef f2_shortcut_rhs
        .define f2_shortcut_rhs .mid(@op_index + 1, 9999, {f2_tmp})

        .undef f2_tmp

        ;; Post-process
        .if .xmatch({f2_shortcut_op}, GOTO) || .xmatch({f2_shortcut_op}, JUMP)
          ;; `GOTO`/`JUMP` - RHS should be target
          .if .tcount({f2_shortcut_rhs}) = 0
            .define f2_token_list f2_shortcut_rhs ; for error logging
            F2_ERR_EXPECTED .sprintf("target after %s", .string(f2_shortcut_op))
          .endif
        .elseif .xmatch({f2_shortcut_op}, BREAK) || .xmatch({f2_shortcut_op}, REDO) || .xmatch({f2_shortcut_op}, CONTINUE)
          ;; `BREAK`/`REDO`/`CONTINUE` - RHS should be empty, rewritten to appropriate loop identifier
          .if .tcount({f2_shortcut_rhs}) <> 0
            .define f2_token_list f2_shortcut_rhs ; for error logging
            F2_ERR_EXPECTED .sprintf("nothing after %s", .string(f2_shortcut_op))
          .endif
          .undef f2_shortcut_rhs
          .if .xmatch({f2_shortcut_op}, BREAK)
            .define f2_shortcut_rhs __flow_loop_ident__ {"break"}
          .elseif  .xmatch({f2_shortcut_op}, REDO)
            .define f2_shortcut_rhs __flow_loop_ident__ {"start"}
          .elseif  .xmatch({f2_shortcut_op}, CONTINUE)
            .define f2_shortcut_rhs __flow_loop_ident__ {"continue"}
          .else
            F2_ERR_UNREACHED
          .endif
        .elseif .xmatch({f2_shortcut_op}, RETURN) || .xmatch({f2_shortcut_op}, THEN)
          ;; `RETURN`/`THEN` - as is
        .else
          F2_ERR_UNREACHED
        .endif
.endmacro

.macro IF arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8
  _FLOW_STATEMENT "IF",arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8

        F2_FIND_SHORTCUT
        .if .tcount({f2_shortcut_op}) > 0
          .if .xmatch({f2_shortcut_op}, RETURN)
            .local @skip
            F2_PARSE_AND_GEN_BIF @skip,{f2_params}
            ;; RHS explicitly passed w/o {} to allow expansion
            _CALL_HELPER f2_shortcut_rhs
            rts
            @skip := *
          .elseif .xmatch({f2_shortcut_op}, THEN)
            .local @skip
            F2_PARSE_AND_GEN_BIF @skip,{f2_params}
            _FLOW_END_STATEMENT ; Allow RHS to be a statement on its own
            f2_shortcut_rhs
            _FLOW_STATEMENT "IF"
            @skip := *
          .else
            .if .xmatch({f2_shortcut_op}, JUMP)
              .undef f2_force_longbranch
              .define f2_force_longbranch 1
            .endif
            F2_PARSE_AND_GEN_BIT {f2_shortcut_rhs},{f2_params}
          .endif
       .else
          __INC_IDENT__ __flow_branch_depth__
          __INC_IDENT__ __flow_branch_count_at_depth__
          __INC_IDENT__ __flow_branch_ident_counter__

          .local no_match
          no_match := __flow_branch_ident_block__

          F2_PARSE_AND_GEN_BIF no_match,{f2_params}
        .endif

        .undef f2_shortcut_op
        .undef f2_shortcut_rhs
  _FLOW_END_STATEMENT
.endmacro

.macro ELSE_IF arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8
  _FLOW_STATEMENT "ELSE_IF",arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8

        jmp     __flow_branch_ident__ {"endif"}
        __flow_branch_ident_block__ := *
        __INC_IDENT__ __flow_branch_ident_counter__

        .local no_match
        no_match := __flow_branch_ident_block__

        F2_PARSE_AND_GEN_BIF no_match,{f2_params}

  _FLOW_END_STATEMENT
.endmacro

.macro ELSE
  _FLOW_STATEMENT "ELSE"
        jmp     __flow_branch_ident__ {"endif"}
        __flow_branch_ident_block__ := *
  _FLOW_END_STATEMENT
.endmacro

.macro END_IF
  _FLOW_STATEMENT "ELSE"
    .ifndef __flow_branch_ident_block__
        __FLOW_LOG__ "no else"
        __flow_branch_ident_block__ := *
    .endif

        __flow_branch_ident__ {"endif"} := *
        .refto __flow_branch_ident__ {"endif"}

        __DEC_IDENT__ __flow_branch_depth__
  _FLOW_END_STATEMENT
.endmacro

.macro ENDIF
        .error "Do you mean END_IF ?"
        .exitmacro
.endmacro


;;; ============================================================
;;; DO / REDO_IF / CONTINUE_IF / BREAK_IF / WHILE or REPEAT / UNTIL
;;; ============================================================

;;; Usage:
;;;     DO
;;;     ...
;;;     BREAK_IF <condition> ; optional
;;;     ...
;;;     REDO_IF <condition> ; optional
;;;     ...
;;;     CONTINUE_IF <condition> ; optional
;;;     ...
;;;     WHILE <condition>
;;;
;;;     REPEAT
;;;     ...
;;;     UNTIL <condition>
;;;
;;;     REPEAT
;;;     ...
;;;     FOREVER
;;;
;;;     DO
;;;     ...
;;;     DONE
;;;
;;; Macros:
;;;     DO              aliases: REPEAT
;;;     WHILE           branch to start of loop body if condition is true
;;;     UNTIL           branch to start of loop body if condition is false
;;;     FOREVER         unconditional jump to start of loop body
;;;     DONE            does not loop (works well with REDO_IF, etc)
;;;
;;;     REDO_IF         conditionally branches to start of loop body
;;;     CONTINUE_IF     conditionally branches to end of loop body
;;;     BREAK_IF        conditionally branches to after end of loop
;;;
;;; Example:
;;;     DO
;;;   eg_redo:
;;;       nop
;;;       REDO_IF Y = #1       ; conditionally branches to `eg_redo`
;;;       nop
;;;       CONTINUE_IF Y = #2   ; conditionally branches to `eg_continue`
;;;       nop
;;;       BREAK_IF Y = #3      ; conditionally branches to `eg_break`
;;;       nop
;;;   eg_continue:
;;;     WHILE inx : X < #30    ; 0+ statements, conditional branch to `eg_redo`
;;;   eg_break:

;;; A numeric variable for the current nesting depth of control flow
;;; structures. Incremented when entering a structure, decremented
;;; when leaving.
.define __flow_loop_depth__ ::__loop_depth__

;;; A numeric variable for the "Nth" control flow structure (if,
;;; do/while, etc) at depth D. Used to mint various identifiers unique
;;; to each, without using scopes. Incremented when entering a
;;; structure.
.define __flow_loop_count_at_depth__ ::.ident(.sprintf("__flow_loop_cad_%d__", __flow_loop_depth__))

;;; Produce a unique identifier within this control flow structure.
;;; Usage: `__flow_loop_ident__ {"else"}`
.define __flow_loop_ident__(prefix) ::.ident(.sprintf("__flow_loop_id_%s_%d_%d__", prefix, __flow_loop_depth__, __flow_loop_count_at_depth__))

;;; Produce unique identifiers for the end of each block
.define __flow_loop_ident_counter__ __flow_loop_ident__ {"counter"}
.define __flow_loop_ident_block__ __flow_loop_ident__ {.sprintf("eol%d", __flow_loop_ident_counter__)}

.macro DO
  _FLOW_STATEMENT "DO"
        __INC_IDENT__ __flow_loop_depth__
        __INC_IDENT__ __flow_loop_count_at_depth__

        __flow_loop_ident__ {"start"} := *
  _FLOW_END_STATEMENT
.endmacro

.define REPEAT DO

.macro REDO_IF arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8
  _FLOW_STATEMENT "REDO_IF",arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8

        .local @redo
        @redo := __flow_loop_ident__ {"start"}

        F2_PARSE_AND_GEN_BIT @redo,{f2_params}

  _FLOW_END_STATEMENT
.endmacro

.macro CONTINUE_IF arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8
  _FLOW_STATEMENT "CONTINUE_IF",arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8

        .local @continue
        @continue := __flow_loop_ident__ {"continue"}

        F2_PARSE_AND_GEN_BIT @continue,{f2_params}

  _FLOW_END_STATEMENT
.endmacro

.macro BREAK_IF arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8
  _FLOW_STATEMENT "BREAK_IF",arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8

        .local @break
        @break := __flow_loop_ident__ {"break"}

        F2_PARSE_AND_GEN_BIT @break,{f2_params}

  _FLOW_END_STATEMENT
.endmacro

.macro WHILE arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8
  _FLOW_STATEMENT "WHILE",arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8

        .local redo
        redo := __flow_loop_ident__ {"start"}

        __flow_loop_ident__ {"continue"} := *
        .refto __flow_loop_ident__ {"continue"}

        F2_PARSE_AND_GEN_BIT redo,{f2_params}

        __flow_loop_ident__ {"break"} := *
        .refto __flow_loop_ident__ {"break"}

        __DEC_IDENT__ __flow_loop_depth__

  _FLOW_END_STATEMENT
.endmacro

.macro UNTIL arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8
  _FLOW_STATEMENT "UNTIL",arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8

        .local redo
        redo := __flow_loop_ident__ {"start"}

        __flow_loop_ident__ {"continue"} := *
        .refto __flow_loop_ident__ {"continue"}

        F2_PARSE_AND_GEN_BIF redo,{f2_params}

        __flow_loop_ident__ {"break"} := *
        .refto __flow_loop_ident__ {"break"}

        __DEC_IDENT__ __flow_loop_depth__

  _FLOW_END_STATEMENT
.endmacro

.macro FOREVER
  _FLOW_STATEMENT "FOREVER",arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8

        .local redo
        redo := __flow_loop_ident__ {"start"}

        ;; NOTE: The `continue` label here points at start of the
        ;; block (i.e. `redo` label) not the end of the block (i.e.
        ;; the `JMP` statement) to save cycles.
        __flow_loop_ident__ {"continue"} := redo
        .refto __flow_loop_ident__ {"continue"}

        jmp     redo

        __flow_loop_ident__ {"break"} := *
        .refto __flow_loop_ident__ {"break"}

        __DEC_IDENT__ __flow_loop_depth__

  _FLOW_END_STATEMENT
.endmacro

.macro DONE
  _FLOW_STATEMENT "DONE",arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8

        __flow_loop_ident__ {"continue"} := *
        .refto __flow_loop_ident__ {"continue"}

        __flow_loop_ident__ {"break"} := *
        .refto __flow_loop_ident__ {"break"}

        __DEC_IDENT__ __flow_loop_depth__

  _FLOW_END_STATEMENT
.endmacro

;;; ============================================================
;;; RTS_IF
;;; ============================================================

;;; Macros:
;;;     RTS_IF

.macro RTS_IF arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8
  _FLOW_STATEMENT "RTS_IF",arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8

        .local skip

        F2_PARSE_AND_GEN_BIF skip,{f2_params}

        rts
        skip := *

  _FLOW_END_STATEMENT
.endmacro


;;; ============================================================
;;; Flag Aliases
;;; ============================================================

.define EQ       ZS
.define ZERO     ZS
.define NE       ZC
.define NOT_ZERO ZC
.define NEG      NS
.define POS      NC
.define GE       CS
.define LT       CC

;;; ============================================================
;;;
;;; Function Calls
;;;
;;; ============================================================

;;; * CALL proc, args...
;;; * TAIL_CALL proc, args...
;;; * RETURN args...
;;;   * also IF cond RETURN args, ... (with condition micro-syntax above)
;;; * FALL_THROUGH_TO proc, args...
;;;
;;; Args take the form of (pseudo-)register or flag assignments, and
;;; loads/clears/sets are emitted in the order given. CALL produces a
;;; JSR, TAIL_CALL produces a JMP, and RETURN produces RTS.
;;; FALL_THROUGH_TO produces nothing, but prevents refactoring
;;; mistakes.
;;;
;;; Registers/pseudo-registers are: A, X, Y, AX, AY, XY, YA
;;; Expressions can be anything supported by the LD* ops/pseudo-ops.
;;; e.g. CALL Proc, AX=ptr, Y=#kOptions
;;;
;;; Flags are: C, D
;;; Expressions must be constant (e.g. 0, 1, kConst, etc)
;;; e.g. CALL Proc, C=1

.macro CALL target,arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8,arg9
    _FLOW_STATEMENT "CALL"
    _CALL_HELPER {arg1},{arg2},{arg3},{arg4},{arg5},{arg6},{arg7},{arg8},{arg9}
        jsr     target
    _FLOW_END_STATEMENT
.endmacro

.macro TAIL_CALL target,arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8,arg9
    _FLOW_STATEMENT "TAIL_CALL"
    _CALL_HELPER {arg1},{arg2},{arg3},{arg4},{arg5},{arg6},{arg7},{arg8},{arg9}
        jmp     target
    _FLOW_END_STATEMENT
.endmacro

.macro RETURN arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8,arg9
    _FLOW_STATEMENT "RETURN"
    _CALL_HELPER {arg1},{arg2},{arg3},{arg4},{arg5},{arg6},{arg7},{arg8},{arg9}
        rts
    _FLOW_END_STATEMENT
.endmacro

.macro FALL_THROUGH_TO target,arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8,arg9
    _FLOW_STATEMENT "FALL_THROUGH_TO"
    _CALL_HELPER {arg1},{arg2},{arg3},{arg4},{arg5},{arg6},{arg7},{arg8},{arg9}
        .assert * = (target), error, .sprintf("%s: Target not adjacent: '%s'", __flow_statement__, .string(target))
    _FLOW_END_STATEMENT
.endmacro

.macro _CALL_HELPER arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8,arg9
    .ifblank arg1
        ;; nothing
    .elseif .xmatch({arg2},X) || .xmatch({arg2},Y)
        ;; Allow calling like: A=table,x
        _CALL_EXPR {arg1,arg2}
        _CALL_HELPER {arg3},{arg4},{arg5},{arg6},{arg7},{arg8},{arg9}
    .else
        _CALL_EXPR {arg1}
        _CALL_HELPER {arg2},{arg3},{arg4},{arg5},{arg6},{arg7},{arg8},{arg9}
    .endif
.endmacro

.define __flow_call_load_type_register__ 1
.define __flow_call_load_type_flag__ 2

.macro _CALL_EXPR arg

    .define f2_token_list arg

        ;; --------------------------------------------------
        ;; Parsing

        ;; '@' is used for numeric variables so they don't interfere
        ;; with cheap local labels in user code.

    .local @__flow_call_load_type__

    .if .xmatch({.left(1,{f2_token_list})}, A)
      .define f2_op_str "A"
      .define f2_op lda
      @__flow_call_load_type__ .set __flow_call_load_type_register__
    .elseif .xmatch({.left(1,{f2_token_list})}, X)
      .define f2_op_str "X"
      .define f2_op ldx
      @__flow_call_load_type__ .set __flow_call_load_type_register__
    .elseif .xmatch({.left(1,{f2_token_list})}, Y)
      .define f2_op_str "Y"
      .define f2_op ldy
      @__flow_call_load_type__ .set __flow_call_load_type_register__
    .elseif .xmatch({.left(1,{f2_token_list})}, AX)
      .define f2_op_str "AX"
      .define f2_op ldax
      @__flow_call_load_type__ .set __flow_call_load_type_register__
    .elseif .xmatch({.left(1,{f2_token_list})}, AY)
      .define f2_op_str "AY"
      .define f2_op lday
      @__flow_call_load_type__ .set __flow_call_load_type_register__
    .elseif .xmatch({.left(1,{f2_token_list})}, YA)
      .define f2_op_str "YA"
      .define f2_op ldya
      @__flow_call_load_type__ .set __flow_call_load_type_register__
    .elseif .xmatch({.left(1,{f2_token_list})}, XY)
      .define f2_op_str "XY"
      .define f2_op ldxy
      @__flow_call_load_type__ .set __flow_call_load_type_register__
    .elseif .xmatch({.left(1,{f2_token_list})}, C)
      .define f2_op_str "C"
      @__flow_call_load_type__ .set __flow_call_load_type_flag__
    .elseif .xmatch({.left(1,{f2_token_list})}, D)
      .define f2_op_str "D"
      @__flow_call_load_type__ .set __flow_call_load_type_flag__
    .else
      F2_ERR_EXPECTED "'reg=...'"
    .endif

        ;; --------------------------------------------------
        ;; Validation

    .if !(.xmatch({.mid(1,1,{f2_token_list})}, =))
      F2_ERR .sprintf("Expected '=' after register '%s'", f2_op_str)
    .endif

    .define f2_rhs .right(.tcount({f2_token_list})-2, {f2_token_list})

    .if .tcount({f2_rhs}) = 0
      F2_ERR .sprintf("Expected expression after '%s='", f2_op_str)
    .endif

    .if @__flow_call_load_type__ = __flow_call_load_type_register__
      F2_CHECK_NONIMM {f2_rhs}, .sprintf("in '%s=expr' assignment", f2_op_str)
    .elseif @__flow_call_load_type__ = __flow_call_load_type_flag__
      .if .tcount({f2_token_list}) <> 3
        F2_ERR .sprintf("Unexpected tokens after '%s=...'", f2_op_str)
      .endif

      .if !.const(f2_rhs)
        F2_ERR .sprintf("Expected constant expression after '%s='", f2_op_str)
      .endif

      .if f2_rhs
        .if .xmatch({f2_op_str}, "C")
          .define f2_op SEC
        .elseif .xmatch({f2_op_str}, "D")
          .define f2_op SED
        .endif
      .else
        .if .xmatch({f2_op_str}, "C")
          .define f2_op CLC
        .elseif .xmatch({f2_op_str}, "D")
          .define f2_op CLD
        .endif
      .endif

    .else
      F2_ERR_UNREACHED
    .endif

        ;; --------------------------------------------------
        ;; Code generation

    .if @__flow_call_load_type__ = __flow_call_load_type_register__
        f2_op     f2_rhs
    .elseif @__flow_call_load_type__ = __flow_call_load_type_flag__
        f2_op
    .else
      F2_ERR_UNREACHED
    .endif

    .undef f2_op_str
    .undef f2_op

    .undef f2_rhs
    .undef f2_token_list
.endmacro

;;; ============================================================
;;;
;;; Typed Assignments
;;;
;;; ============================================================

;;; * SET type target = arg
;;; * SET type target += arg
;;; * SET type target -= arg
;;; * SET type target <<= #const
;;; * SET type target >>= #const
;;; * SET type target = lhs binop rhs
;;; * SET type ++var
;;; * SET type --var
;;; Types: u8 u16 s16 u24 u32
;;; Binary operators: + -
;;;
;;; Caveats:
;;; * Combining +=/-= and +/- is not supported
;;; * Using +/- within arg or lhs requires wrapping in parentheses
;;; * Shifts use X as loop counter; append `, USE_Y` to use Y instead
;;; * For u16/s16, `arg`, `lhs` and `rhs` can be `AX` or `XY`
;;; * For u16/s16 add/subtract, `arg` and `rhs` can be prefixed by u8

;;; Parse `f2_token_list` up to an assignment operator (=, +=, -=, <<=, >>=); defines `f2_target` (caller must .undef it)
.macro F2_PARSE_TO_ASSIGNMENT_OP
        .local @op_index
        @op_index .set -1
        .repeat .tcount({f2_token_list}), tindex
          .if @op_index = -1
            F2_CHECK_BAD_PREFIX_OP_AT tindex
            .if .xmatch({.mid(tindex, 1, {f2_token_list})}, =  ) || \
                .xmatch({.mid(tindex, 2, {f2_token_list})}, += ) || \
                .xmatch({.mid(tindex, 2, {f2_token_list})}, -= ) || \
                .xmatch({.mid(tindex, 2, {f2_token_list})}, <<=) || \
                .xmatch({.mid(tindex, 2, {f2_token_list})}, >>=)
              @op_index .set tindex
            .endif
          .endif
        .endrepeat
        .if @op_index = -1
          @op_index .set .tcount({f2_token_list})
        .endif

        .define f2_tmp f2_token_list
        .undef f2_token_list
        .define f2_target .left(@op_index, {f2_tmp})
        .define f2_token_list .mid(@op_index, 9999, {f2_tmp})
        .undef f2_tmp
.endmacro

;;; Parse `f2_token_list` up to a supported math operator (+, -); defines `f2_lhs` (caller must .undef it)
;;; Handles parenthesized expressions.
.macro F2_PARSE_TO_MATH_OP
        .local @pdepth
        @pdepth .set 0

        .local @op_index
        @op_index .set -1
        .repeat .tcount({f2_token_list}), tindex
          .if @op_index = -1
            .define f2_tok .mid(tindex, 1, {f2_token_list})
            .if .xmatch({f2_tok}, {(})
              @pdepth .set @pdepth + 1
            .elseif .xmatch({f2_tok}, {)})
              @pdepth .set @pdepth - 1
            .elseif @pdepth = 0 && (.xmatch({f2_tok}, {+}) ||  .xmatch({f2_tok}, {-}))
              @op_index .set tindex
            .endif
            .undef f2_tok
          .endif
        .endrepeat
        .if @op_index = -1
          @op_index .set .tcount({f2_token_list})
        .endif

        .define f2_tmp f2_token_list
        .undef f2_token_list
        .define f2_lhs .left(@op_index, {f2_tmp})
        .define f2_token_list .mid(@op_index, 9999, {f2_tmp})
        .undef f2_tmp
.endmacro

.macro F2_CODEGEN_LOOP shift_op, load_op, decr_op, count, target
        .if (count) = 0
          F2_ERR_EXPECTED "non-zero count"
        .elseif (count) = 1
          F2_EMIT shift_op target
        .else
          .local @loop
          F2_EMIT load_op #count
@loop:    F2_EMIT shift_op target
          F2_EMIT decr_op
          bne @loop
        .endif
.endmacro

.macro F2_CODEGEN_INCDEC type, op, arg
        .if .xmatch({type}, u8)
          .if .xmatch({op}, {++})
            F2_EMIT inc arg
          .elseif .xmatch({op}, {--})
            F2_EMIT dec arg
          .else
            F2_ERR_UNREACHED
          .endif
        .elseif .xmatch({type}, u16) || .xmatch({type}, s16)
          .if .xmatch({op}, {++})
            F2_EMIT inc16 arg
          .elseif .xmatch({op}, {--})
            F2_EMIT dec16 arg
          .endif
        .elseif .xmatch({type}, u24)
          .if .xmatch({op}, {++})
            F2_EMIT inc24 arg
          .elseif .xmatch({op}, {--})
            F2_EMIT dec24 arg
          .else
            F2_ERR_UNREACHED
          .endif
        .elseif .xmatch({type}, u32)
          .if .xmatch({op}, {++})
            F2_EMIT inc32 arg
          .elseif .xmatch({op}, {--})
            F2_EMIT dec32 arg
          .else
            F2_ERR_UNREACHED
          .endif
        .else
          F2_ERR_UNREACHED
        .endif
.endmacro

.macro SET arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8
  _FLOW_STATEMENT "SET",arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8
        .define f2_token_list f2_params

        ;; Parse type
        .define f2_type .left(1, {f2_token_list})
        .if _f2_is_type {f2_type} || .xmatch({f2_type}, u32)
        .else
          F2_ERR_EXPECTED "type (u8,u16,s16,u24,u32)"
        .endif
        F2_PARSE_CONSUME

        ;; Increment/decrement shortcut?
        .if .xmatch(.left(2, {f2_token_list}), {++}) || .xmatch(.left(2, {f2_token_list}), {--})
          F2_CODEGEN_INCDEC f2_type, .left(2, {f2_token_list}), .mid(2, 9999, {f2_token_list})
        .else

          ;; Parse assignment target
          .if .tcount({f2_token_list}) = 0
            F2_ERR_EXPECTED .sprintf("assignment target")
          .endif
          F2_PARSE_TO_ASSIGNMENT_OP ; .defines `f2_target`
          .if .xmatch({.left(1, {f2_target})}, {(}) && .xmatch({.right(1, {f2_target})}, {)})
            ;; strip parentheses from target expression
            .define f2_tmp f2_target
            .undef f2_target
            .define f2_target .mid(1, .tcount({f2_tmp}) - 2, {f2_tmp})
            .undef f2_tmp
          .endif

          ;; Parse assignment operator
          .if .tcount({f2_token_list}) = 0
            F2_ERR_EXPECTED .sprintf("assignment operator (=, +=, -=, <<=, >>=)")
          .endif
          .if .xmatch({.left(1, {f2_token_list})}, =)
            .define f2_assign_op =
            .define f2_assign_op_str "="
            F2_PARSE_CONSUME
          .elseif .xmatch({.left(2, {f2_token_list})}, +=)
            .define f2_assign_op +=
            .define f2_assign_op_str "+="
            F2_PARSE_CONSUME
            F2_PARSE_CONSUME
          .elseif .xmatch({.left(2, {f2_token_list})}, -=)
            .define f2_assign_op -=
            .define f2_assign_op_str "-="
            F2_PARSE_CONSUME
            F2_PARSE_CONSUME
          .elseif .xmatch({.left(2, {f2_token_list})}, <<=)
            .define f2_assign_op <<=
            .define f2_assign_op_str "<<="
            F2_PARSE_CONSUME
            F2_PARSE_CONSUME
          .elseif .xmatch({.left(2, {f2_token_list})}, >>=)
            .define f2_assign_op >>=
            .define f2_assign_op_str ">>="
            F2_PARSE_CONSUME
            F2_PARSE_CONSUME
          .else
            F2_ERR_UNREACHED
          .endif

          ;; Parse the LHS expression
          .if .tcount({f2_token_list}) = 0
            F2_ERR_EXPECTED .sprintf("argument(s) after operator '%s'", f2_assign_op_str)
          .endif
          F2_PARSE_TO_MATH_OP     ; .defines `f2_lhs`
          F2_CHECK_NONIMM {f2_lhs}, .sprintf("after '%s'", f2_assign_op_str)
          .if .xmatch({.left(1, {f2_lhs})}, {(}) && .xmatch({.right(1, {f2_lhs})}, {)})
            ;; strip parentheses from LHS expression
            .define f2_tmp f2_lhs
            .undef f2_lhs
            .define f2_lhs .mid(1, .tcount({f2_tmp}) - 2, {f2_tmp})
            .undef f2_tmp
          .endif

          .if .tcount({f2_token_list}) = 0
            ;; No binary operator

            .define f2_loop_load ldx
            .define f2_loop_decr dex

            ;; Shift ops require immediate-mode / constant
            .if .xmatch({f2_assign_op}, <<=) || .xmatch({f2_assign_op}, >>=)
              .if .tcount({f2_lhs}) > 2
                .if .xmatch({.right(2, {f2_lhs})}, {, USE_Y})
                  .undef f2_loop_load
                  .undef f2_loop_decr
                  .define f2_loop_load ldy
                  .define f2_loop_decr dey

                  .define f2_tmp f2_lhs
                  .undef f2_lhs
                  .define f2_lhs .left(.tcount({f2_tmp}) - 2, {f2_tmp})
                  .undef f2_tmp
                .endif
              .endif

              .if ! _is_immediate {f2_lhs}
                F2_ERR_EXPECTED .sprintf("immediate argument for '%s'", f2_assign_op_str)
              .endif

              .if !.const(_immediate_value {f2_lhs})
                F2_ERR_EXPECTED .sprintf("constant expression after '%s'", f2_assign_op_str)
              .endif
            .endif

            ;; Code generation
            .if .xmatch({f2_type}, u8)
              .if .xmatch({f2_assign_op}, =)
                F2_EMIT copy8 f2_lhs, f2_target
              .elseif .xmatch({f2_assign_op}, +=)
                F2_EMIT add8 f2_target, f2_lhs, f2_target
              .elseif .xmatch({f2_assign_op}, -=)
                F2_EMIT sub8 f2_target, f2_lhs, f2_target
              .elseif .xmatch({f2_assign_op}, <<=)
                F2_CODEGEN_LOOP asl, f2_loop_load, f2_loop_decr, _immediate_value {f2_lhs}, {f2_target}
              .elseif .xmatch({f2_assign_op}, >>=)
                F2_CODEGEN_LOOP lsr, f2_loop_load, f2_loop_decr, _immediate_value {f2_lhs}, {f2_target}
              .else
                F2_ERR_UNREACHED
              .endif
            .elseif .xmatch({f2_type}, u16) || .xmatch({f2_type}, s16)
              .if .xmatch({f2_assign_op}, =)
                .if .xmatch({f2_target}, AX)
                  F2_EMIT ldax f2_lhs
                .elseif .xmatch({f2_target}, XY)
                  F2_EMIT ldxy f2_lhs
                .elseif .xmatch({f2_lhs}, AX)
                  F2_EMIT stax f2_target
                .elseif .xmatch({f2_lhs}, XY)
                  F2_EMIT stxy f2_target
                .else
                  F2_EMIT copy16 f2_lhs, f2_target
                .endif
              .elseif .xmatch({f2_assign_op}, +=)
                .if .xmatch({f2_lhs}, AX)
                  F2_EMIT addax f2_target
                .elseif .xmatch({f2_lhs}, XY)
                  F2_EMIT addxy f2_target
                .elseif .xmatch({.left(1, {f2_lhs})}, u8)
                  F2_EMIT add16_8 f2_target, _f2_butfirst {f2_lhs}
                .else
                  F2_EMIT add16 f2_target, f2_lhs, f2_target
                .endif
              .elseif .xmatch({f2_assign_op}, -=)
                .if .xmatch({f2_lhs}, AX)
                  F2_EMIT subax f2_target
                .elseif .xmatch({f2_lhs}, XY)
                  F2_EMIT subxy f2_target
                .elseif .xmatch({.left(1, {f2_lhs})}, u8)
                  F2_EMIT sub16_8 f2_target, _f2_butfirst {f2_lhs}
                .else
                  F2_EMIT sub16 f2_target, f2_lhs, f2_target
                .endif
              .elseif .xmatch({f2_assign_op}, <<=)
                F2_CODEGEN_LOOP asl16, f2_loop_load, f2_loop_decr, _immediate_value {f2_lhs}, {f2_target}
              .elseif .xmatch({f2_assign_op}, >>=)
                F2_CODEGEN_LOOP lsr16, f2_loop_load, f2_loop_decr, _immediate_value {f2_lhs}, {f2_target}
              .else
                F2_ERR_UNREACHED
              .endif
            .elseif .xmatch({f2_type}, u24)
              .if .xmatch({f2_assign_op}, =)
                F2_EMIT copy24 f2_lhs, f2_target
              .elseif .xmatch({f2_assign_op}, +=)
                F2_EMIT add24 f2_target, f2_lhs, f2_target
              .elseif .xmatch({f2_assign_op}, -=)
                F2_EMIT sub24 f2_target, f2_lhs, f2_target
              .elseif .xmatch({f2_assign_op}, <<=)
                F2_CODEGEN_LOOP asl24, f2_loop_load, f2_loop_decr, _immediate_value {f2_lhs}, {f2_target}
              .elseif .xmatch({f2_assign_op}, >>=)
                F2_CODEGEN_LOOP lsr24, f2_loop_load, f2_loop_decr, _immediate_value {f2_lhs}, {f2_target}
              .else
                F2_ERR_UNREACHED
              .endif
            .elseif .xmatch({f2_type}, u32)
              .if .xmatch({f2_assign_op}, =)
                F2_EMIT copy32 f2_lhs, f2_target
              .elseif .xmatch({f2_assign_op}, +=)
                F2_EMIT add32 f2_target, f2_lhs, f2_target
              .elseif .xmatch({f2_assign_op}, -=)
                F2_EMIT sub32 f2_target, f2_lhs, f2_target
              .elseif .xmatch({f2_assign_op}, <<=)
                F2_CODEGEN_LOOP asl32, f2_loop_load, f2_loop_decr, _immediate_value {f2_lhs}, {f2_target}
              .elseif .xmatch({f2_assign_op}, >>=)
                F2_CODEGEN_LOOP lsr32, f2_loop_load, f2_loop_decr, _immediate_value {f2_lhs}, {f2_target}
              .else
                F2_ERR_UNREACHED
              .endif
            .else
              F2_ERR_UNREACHED
            .endif

            .undef f2_loop_load
            .undef f2_loop_decr

          .else
            ;; Operator

            .if !(.xmatch({f2_assign_op}, =))
              F2_ERR .sprintf("Unexpected expression after assignment op ('%s')", f2_assign_op_str)
            .endif

            .define f2_binop .left(1, {f2_token_list})
            .if .xmatch({f2_binop}, +)
              .define f2_binop_str "+"
            .elseif .xmatch({f2_binop}, -)
              .define f2_binop_str "-"
            .else
              F2_ERR_UNREACHED
            .endif
            F2_PARSE_CONSUME

            .if .tcount({f2_token_list}) = 0
              F2_ERR_EXPECTED .sprintf("argument(s) after operator '%s'", f2_binop_str)
            .endif
            .define f2_rhs f2_token_list
            .if .xmatch({.left(1, {f2_rhs})}, {(}) && .xmatch({.right(1, {f2_rhs})}, {)})
              ;; strip parentheses from RHS expression
              .define f2_tmp f2_rhs
              .undef f2_rhs
              .define f2_rhs .mid(1, .tcount({f2_tmp}) - 2, {f2_tmp})
              .undef f2_tmp
            .endif
            F2_CHECK_NONIMM {f2_rhs}, .sprintf("in '%s' expression", f2_binop_str)

            ;; Code generation
            .if .xmatch({f2_type}, u8)
              .if .xmatch({f2_binop}, +)
                F2_EMIT add8 f2_lhs, f2_rhs, f2_target
              .elseif .xmatch({f2_binop}, -)
                F2_EMIT sub8 f2_lhs, f2_rhs, f2_target
              .else
                F2_ERR_UNREACHED
              .endif
            .elseif .xmatch({f2_type}, u16) || .xmatch({f2_type}, s16)
              .if .xmatch({f2_binop}, +)
                .if .xmatch({f2_lhs}, AX)
                  F2_EMIT addax f2_rhs, f2_target
                .elseif .xmatch({f2_lhs}, XY)
                  F2_EMIT addxy f2_rhs, f2_target
                .elseif .xmatch({f2_rhs}, AX)
                  F2_EMIT addax f2_lhs, f2_target
                .elseif .xmatch({f2_rhs}, XY)
                  F2_EMIT addxy f2_lhs, f2_target
                .elseif .xmatch({.left(1, {f2_rhs})}, u8)
                  F2_EMIT add16_8 f2_lhs, _f2_butfirst {f2_rhs}, f2_target
                .else
                  F2_EMIT add16 f2_lhs, f2_rhs, f2_target
                .endif
              .elseif .xmatch({f2_binop}, -)
                .if .xmatch({f2_rhs}, AX)
                  F2_EMIT subax f2_lhs, f2_target
                .elseif .xmatch({.left(1, {f2_rhs})}, u8)
                  F2_EMIT sub16_8 f2_lhs, _f2_butfirst {f2_rhs}, f2_target
                .else
                  F2_EMIT sub16 f2_lhs, f2_rhs, f2_target
                .endif
              .else
                F2_ERR_UNREACHED
              .endif
            .elseif .xmatch({f2_type}, u24)
              .if .xmatch({f2_binop}, +)
                F2_EMIT add24 f2_lhs, f2_rhs, f2_target
              .elseif .xmatch({f2_binop}, -)
                F2_EMIT sub24 f2_lhs, f2_rhs, f2_target
              .else
                F2_ERR_UNREACHED
              .endif
            .elseif .xmatch({f2_type}, u32)
              .if .xmatch({f2_binop}, +)
                F2_EMIT add32 f2_lhs, f2_rhs, f2_target
              .elseif .xmatch({f2_binop}, -)
                F2_EMIT sub32 f2_lhs, f2_rhs, f2_target
              .else
                F2_ERR_UNREACHED
              .endif
            .else
              F2_ERR_UNREACHED
            .endif

            .undef f2_rhs
            .undef f2_binop
            .undef f2_binop_str
          .endif

          .undef f2_lhs
          .undef f2_assign_op_str
          .undef f2_assign_op
          .undef f2_target
        .endif

        .undef f2_type
        .undef f2_token_list
  _FLOW_END_STATEMENT
.endmacro
