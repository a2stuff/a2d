
;;; Not included in the package - just used as a reference for
;;; testing that edge cases build and generate the expected code.

;;; The suggested approach is to extending these tests is as follows:
;;;
;;; (1) Write out the test case using macros, e.g.:
;;;
;;;   IF X < #5
;;;   nop
;;;   END_IF
;;;
;;; (2) Comment out the macros, and write the expected output, e.g.:
;;;
;;;   ;; IF X < #5
;;;   cpx #5
;;;   bcs end_if
;;;
;;;   nop
;;;
;;;   ;; END_IF
;;;   end_if := *
;;;
;;; (3) Build, and capture an MD5 of `out/asmtest.system.SYS`
;;;
;;; (4) Switch the code back to the macros:
;;;
;;;   IF X < #5
;;;   nop
;;;   END_IF
;;;
;;; (5) Build, and compare the MD5 of `out/asmtest.system.SYS` with
;;; that from (3). If these don't match, then either the macros aren't
;;; working as expected, or you made a mistake in the transcription in
;;; (2).
;;;
;;; (6) Once they match, commit final code here. There is no need to
;;; capture intermediate states as long as the output is verified
;;; whenever changing the macro definitions.

        .include "../config.inc"

        .include "../inc/macros.inc"

;;; ============================================================
;;; Control Flow Macros - Branch & Loop
;;; ============================================================

;;; --------------------------------------------------
;;; Structure
;;; --------------------------------------------------

;;; IF ... GOTO
@goto_target:
    IF NS GOTO @goto_target

;;; IF
    IF NS
        nop
    END_IF

;;; IF / ELSE
    IF NS
        nop
    ELSE
        nop
    END_IF

;;; IF / ELSE_IF
    IF NS
        nop
    ELSE_IF CS
        nop
    END_IF

;;; IF / multiple ELSE_IF
    IF NS
        nop
    ELSE_IF CS
        nop
    ELSE_IF VS
        nop
    END_IF

;;; IF / ELSE_IF / ELSE
    IF NS
        nop
    ELSE_IF CS
        nop
    ELSE
        nop
    END_IF

;;; --------------------------------------------------
;;; Flag Tests
;;; --------------------------------------------------


;;; IF ... GOTO
@goto_target:
    IF NS GOTO @goto_target

;;; IF
    IF NC
        nop
    END_IF

    IF NOT NC
        nop
    END_IF

;;; ELSE_IF
    IF CS
        nop
    ELSE_IF NC
        nop
    END_IF

    IF CS
        nop
    ELSE_IF NOT NC
        nop
    END_IF

;;; WHILE
    DO
        nop
    WHILE NC

    DO
        nop
    WHILE NOT NC

;;; UNTIL
    REPEAT
        nop
    UNTIL NC

    REPEAT
        nop
    UNTIL NOT NC

;;; FOREVER
    DO
        nop
    FOREVER

    REPEAT
        nop
    FOREVER

;;; BREAK_IF / IF ...  BREAK
    DO
        nop
        BREAK_IF NC
        BREAK_IF NOT NC
        nop
        IF NC BREAK
        IF NOT NC BREAK
        nop
    WHILE CS

    DO
        nop
        BREAK_IF NC
        BREAK_IF NOT NC
        nop
        IF NC BREAK
        IF NOT NC BREAK
        nop
    FOREVER

;;; CONTINUE_IF / IF ... CONTINUE
    DO
        nop
        CONTINUE_IF NC
        CONTINUE_IF NOT NC
        nop
        IF NC CONTINUE
        IF NOT NC CONTINUE
        nop
    WHILE CS

    DO
        ;; NOTE: With `FOREVER`, `CONTINUE_IF` is branches to the
        ;; start of the loop body not the end of the loop body, to
        ;; save a few cycles.
        nop
        CONTINUE_IF NC
        CONTINUE_IF NOT NC
        nop
        IF NC CONTINUE
        IF NOT NC CONTINUE
        nop
    FOREVER

;;; REDO_IF / IF ... REDO
    DO
        nop
        REDO_IF NC
        REDO_IF NOT NC
        nop
        IF NC REDO
        IF NOT NC REDO
        nop
    WHILE CS

    DO
        nop
        REDO_IF NC
        REDO_IF NOT NC
        nop
        IF NC REDO
        IF NOT NC REDO
        nop
    FOREVER

;;; RTS_IF
        RTS_IF NC
        RTS_IF NOT NC

;;; --------------------------------------------------
;;; Register Comparisons
;;; --------------------------------------------------

;;; IF ... GOTO
@goto_target:
    IF A >= #$12 GOTO @goto_target

;;; IF
    IF A >= #$12
        nop
    END_IF

    IF NOT A >= #$12
        nop
    END_IF

;;; ELSE_IF
    IF CS
        nop
    ELSE_IF A < #$12
        nop
    END_IF

    IF CS
        nop
    ELSE_IF NOT A < #$12
        nop
    END_IF

;;; WHILE
    DO
        nop
    WHILE A < #$12

    DO
        nop
    WHILE NOT A < #$12

;;; UNTIL
    REPEAT
        nop
    UNTIL A < #$12

    REPEAT
        nop
    UNTIL NOT A < #$12

;;; BREAK_IF / IF ... BREAK
    DO
        nop
        BREAK_IF A < #$12
        BREAK_IF NOT A < #$12
        nop
        IF A < #$12 BREAK
        IF NOT A < #$12 BREAK
        nop
    WHILE CS

;;; REDO_IF / IF ... REDO
    DO
        nop
        REDO_IF A < #$12
        REDO_IF NOT A < #$12
        nop
        IF A < #$12 REDO
        IF NOT A < #$12 REDO
        nop
    WHILE CS

;;; CONTINUE_IF / IF ... CONTINUE
    DO
        nop
        CONTINUE_IF A < #$12
        CONTINUE_IF NOT A < #$12
        nop
        IF A < #$12 CONTINUE
        IF NOT A < #$12 CONTINUE
        nop
    WHILE CS

;;; RTS_IF
        RTS_IF A < #$12
        RTS_IF NOT A < #$12

;;; --------------------------------------------------
;;; Index Registers
;;; --------------------------------------------------

table := *

;;; IF ... GOTO
@goto_target:
    IF A >= table,x GOTO @goto_target

;;; IF
    IF A >= table,x
        nop
    END_IF

;;; ELSE_IF
    IF CS
        nop
    ELSE_IF A < table,y
        nop
    END_IF

;;; WHILE
    DO
        nop
    WHILE A < table,y

;;; UNTIL
    REPEAT
        nop
    UNTIL A < table,y

;;; BREAK_IF / IF ... BREAK
    DO
        nop
        BREAK_IF A < table,y
        nop
        IF A < table,y BREAK
        nop
    WHILE CS

;;; REDO_IF / IF ... REDO
    DO
        nop
        REDO_IF A < table,y
        nop
        IF A < table,y REDO
        nop
    WHILE CS

;;; CONTINUE_IF / IF ... CONTINUE
    DO
        nop
        CONTINUE_IF A < table,y
        nop
        IF A < table,y CONTINUE
        nop
    WHILE CS

;;; RTS_IF
        RTS_IF A < table,y

;;; --------------------------------------------------
;;; IN / NOT_IN operators
;;; --------------------------------------------------

;;; IF ... IN / NOT_IN... GOTO
@goto_target:
    IF A IN #1, #2, #3 GOTO @goto_target
    IF A NOT_IN #1, #2, #3 GOTO @goto_target

;;; IF ... IN / NOT_IN
    IF A IN #1, #2, #3
        nop
    END_IF

    IF A NOT_IN #1, #2, #3
        nop
    END_IF

    IF NOT A IN #1, #2, #3
        nop
    END_IF

    IF NOT A NOT_IN #1, #2, #3
        nop
    END_IF

;;; ELSE_IF ... IN / NOT_IN
    IF CS
        nop
    ELSE_IF A IN #1, #2, #3
        nop
    END_IF

    IF CS
        nop
    ELSE_IF A NOT_IN #1, #2, #3
        nop
    END_IF

    IF CS
        nop
    ELSE_IF NOT A IN #1, #2, #3
        nop
    END_IF

    IF CS
        nop
    ELSE_IF NOT A NOT_IN #1, #2, #3
        nop
    END_IF

;;; WHILE ... IN / NOT_IN
    DO
        nop
    WHILE A IN #1, #2, #3

    DO
        nop
    WHILE A NOT_IN #1, #2, #3

    DO
        nop
    WHILE NOT A IN #1, #2, #3

    DO
        nop
    WHILE NOT A NOT_IN #1, #2, #3

;;; UNTIL ... IN / NOT_IN
    REPEAT
        nop
    UNTIL A IN #1, #2, #3

    REPEAT
        nop
    UNTIL A NOT_IN #1, #2, #3

    REPEAT
        nop
    UNTIL NOT A IN #1, #2, #3

    REPEAT
        nop
    UNTIL NOT A NOT_IN #1, #2, #3

;;; BREAK_IF ... IN / NOT_IN
    DO
        nop
        BREAK_IF X IN #1, #2, #3
        nop
        IF X IN #1, #2, #3 BREAK
        nop
    WHILE CC

    DO
        nop
        BREAK_IF X NOT_IN #1, #2, #3
        nop
        IF X NOT_IN #1, #2, #3 BREAK
        nop
    WHILE CC

    DO
        nop
        BREAK_IF NOT X IN #1, #2, #3
        nop
        IF NOT X IN #1, #2, #3 BREAK
        nop
    WHILE CC

    DO
        nop
        BREAK_IF NOT X NOT_IN #1, #2, #3
        nop
        IF NOT X NOT_IN #1, #2, #3 BREAK
        nop
    WHILE CC

;;; REDO_IF ... IN / NOT_IN
    DO
        nop
        REDO_IF X IN #1, #2, #3
        nop
        IF X IN #1, #2, #3 REDO
        nop
    WHILE CC

    DO
        nop
        REDO_IF X NOT_IN #1, #2, #3
        nop
        IF X NOT_IN #1, #2, #3 REDO
        nop
    WHILE CC

    DO
        nop
        REDO_IF NOT X IN #1, #2, #3
        nop
        IF NOT X IN #1, #2, #3 REDO
        nop
    WHILE CC

    DO
        nop
        REDO_IF NOT X NOT_IN #1, #2, #3
        nop
        IF NOT X NOT_IN #1, #2, #3 REDO
        nop
    WHILE CC

;;; CONTINUE_IF ... IN / NOT_IN
    DO
        nop
        CONTINUE_IF X IN #1, #2, #3
        nop
        IF X IN #1, #2, #3 CONTINUE
        nop
    WHILE CC

    DO
        nop
        CONTINUE_IF X NOT_IN #1, #2, #3
        nop
        IF X NOT_IN #1, #2, #3 CONTINUE
        nop
    WHILE CC

    DO
        nop
        CONTINUE_IF NOT X IN #1, #2, #3
        nop
        IF NOT X IN #1, #2, #3 CONTINUE
        nop
    WHILE CC

    DO
        nop
        CONTINUE_IF NOT X NOT_IN #1, #2, #3
        nop
        IF NOT X NOT_IN #1, #2, #3 CONTINUE
        nop
    WHILE CC

;;; RTS_IF ... IN / NOT_IN
        nop
        RTS_IF X IN #1, #2, #3
        nop

        nop
        RTS_IF X NOT_IN #1, #2, #3
        nop

        nop
        RTS_IF NOT X IN #1, #2, #3
        nop

        nop
        RTS_IF NOT X NOT_IN #1, #2, #3
        nop

;;; --------------------------------------------------
;;; BETWEEN / NOT_BETWEEN operators
;;; --------------------------------------------------

;;; IF ... BETWEEN / NOT_BETWEEN ... GOTO
@goto_target:
    IF A BETWEEN #'0', #'9' GOTO @goto_target
    IF A NOT_BETWEEN #'0', #'9' GOTO @goto_target

;;; IF ... BETWEEN / NOT_BETWEEN
    IF A BETWEEN #'0', #'9'
        nop
    END_IF

    IF A NOT_BETWEEN #'0', #'9'
        nop
    END_IF

    IF NOT A BETWEEN #'0', #'9'
        nop
    END_IF

    IF NOT A NOT_BETWEEN #'0', #'9'
        nop
    END_IF

;;; ELSE_IF ... BETWEEN / NOT_BETWEEN
    IF CS
        nop
    ELSE_IF A BETWEEN #'0', #'9'
        nop
    END_IF

    IF CS
        nop
    ELSE_IF A NOT_BETWEEN #'0', #'9'
        nop
    END_IF

    IF CS
        nop
    ELSE_IF NOT A BETWEEN #'0', #'9'
        nop
    END_IF

    IF CS
        nop
    ELSE_IF NOT A NOT_BETWEEN #'0', #'9'
        nop
    END_IF

;;; WHILE ... BETWEEN / NOT_BETWEEN
    DO
        nop
    WHILE A BETWEEN #'A', #'Z'

    DO
        nop
    WHILE A NOT_BETWEEN #'A', #'Z'

    DO
        nop
    WHILE NOT A BETWEEN #'A', #'Z'

    DO
        nop
    WHILE NOT A NOT_BETWEEN #'A', #'Z'

;;; UNTIL ... BETWEEN / NOT_BETWEEN
    REPEAT
        nop
    UNTIL A BETWEEN #'A', #'Z'

    REPEAT
        nop
    UNTIL A NOT_BETWEEN #'A', #'Z'

    REPEAT
        nop
    UNTIL NOT A BETWEEN #'A', #'Z'

    REPEAT
        nop
    UNTIL NOT A NOT_BETWEEN #'A', #'Z'

;;; BREAK_IF ... BETWEEN / NOT_BETWEEN
    DO
        nop
        BREAK_IF A BETWEEN #'A', #'Z'
        nop
        IF A BETWEEN #'A', #'Z' BREAK
        nop
    WHILE CS

    DO
        nop
        BREAK_IF A NOT_BETWEEN #'A', #'Z'
        nop
        IF A NOT_BETWEEN #'A', #'Z' BREAK
        nop
    WHILE CS

    DO
        nop
        BREAK_IF NOT A BETWEEN #'A', #'Z'
        nop
        IF NOT A BETWEEN #'A', #'Z' BREAK
        nop
    WHILE CS

    DO
        nop
        BREAK_IF NOT A NOT_BETWEEN #'A', #'Z'
        nop
        IF NOT A NOT_BETWEEN #'A', #'Z' BREAK
        nop
    WHILE CS

;;; REDO_IF ... BETWEEN / NOT_BETWEEN
    DO
        nop
        REDO_IF A BETWEEN #'A', #'Z'
        nop
        IF A BETWEEN #'A', #'Z' REDO
        nop
    WHILE CS

    DO
        nop
        REDO_IF A NOT_BETWEEN #'A', #'Z'
        nop
        IF A NOT_BETWEEN #'A', #'Z' REDO
        nop
    WHILE CS

    DO
        nop
        REDO_IF NOT A BETWEEN #'A', #'Z'
        nop
        IF NOT A BETWEEN #'A', #'Z' REDO
        nop
    WHILE CS

    DO
        nop
        REDO_IF NOT A NOT_BETWEEN #'A', #'Z'
        nop
        IF NOT A NOT_BETWEEN #'A', #'Z' REDO
        nop
    WHILE CS

;;; CONTINUE_IF ... BETWEEN / NOT_BETWEEN
    DO
        nop
        CONTINUE_IF A BETWEEN #'A', #'Z'
        nop
        IF A BETWEEN #'A', #'Z' CONTINUE
        nop
    WHILE CS

    DO
        nop
        CONTINUE_IF A NOT_BETWEEN #'A', #'Z'
        nop
        IF A NOT_BETWEEN #'A', #'Z' CONTINUE
        nop
    WHILE CS

    DO
        nop
        CONTINUE_IF NOT A BETWEEN #'A', #'Z'
        nop
        IF NOT A BETWEEN #'A', #'Z' CONTINUE
        nop
    WHILE CS

    DO
        nop
        CONTINUE_IF NOT A NOT_BETWEEN #'A', #'Z'
        nop
        IF NOT A NOT_BETWEEN #'A', #'Z' CONTINUE
        nop
    WHILE CS

;;; RTS_IF ... BETWEEN / NOT_BETWEEN
        RTS_IF A BETWEEN #'0', #'9'

        RTS_IF A NOT_BETWEEN #'0', #'9'

        RTS_IF NOT A BETWEEN #'0', #'9'

        RTS_IF NOT A NOT_BETWEEN #'0', #'9'

;;; --------------------------------------------------
;;; Typed Comparisons
;;; --------------------------------------------------

var1 := *
var2 := *

;;; u8
@goto_target:
    IF u8 var1 = var2 GOTO @goto_target

    IF u8 var1 = var2
        nop
    END_IF
    IF u8 var1 = #12
        nop
    END_IF

    IF u8 var1 <> var2
        nop
    END_IF
    IF u8 var1 <> #12
        nop
    END_IF

    IF u8 var1 < var2
        nop
    END_IF
    IF u8 var1 < #12
        nop
    END_IF

    IF u8 var1 > var2
        nop
    END_IF
    IF u8 var1 > #12
        nop
    END_IF

    IF u8 var1 >= var2
        nop
    END_IF
    IF u8 var1 >= #12
        nop
    END_IF

    IF u8 var1 <= var2
        nop
    END_IF
    IF u8 var1 <= #12
        nop
    END_IF

        ;; #0 special cases
    IF u8 var1 = #0
        nop
    END_IF
    IF u8 var1 <> #0
        nop
    END_IF

    IF u16 var1 = #0
        nop
    END_IF
    IF u16 var1 <> #0
        nop
    END_IF

    IF s16 var1 = #0
        nop
    END_IF
    IF s16 var1 <> #0
        nop
    END_IF



        ;; prefix operators
    DO
        nop
    WHILE u8 ++var1 < #12
    DO
        nop
    WHILE u8 --var1 >= #12
    DO
        nop
    WHILE u8 --var1 > #0

;;; u16
@goto_target:
    IF u16 var1 = var2 GOTO @goto_target

    IF u16 var1 = var2
        nop
    END_IF
    IF u16 var1 = #1234
        nop
    END_IF

    IF u16 var1 <> var2
        nop
    END_IF
    IF u16 var1 <> #1234
        nop
    END_IF

    IF u16 var1 < var2
        nop
    END_IF
    IF u16 var1 < #1234
        nop
    END_IF

    IF u16 var1 > var2
        nop
    END_IF
    IF u16 var1 > #1234
        nop
    END_IF

    IF u16 var1 >= var2
        nop
    END_IF
    IF u16 var1 >= #1234
        nop
    END_IF

    IF u16 var1 <= var2
        nop
    END_IF
    IF u16 var1 <= #1234
        nop
    END_IF

        ;; prefix operators
    DO
        nop
    WHILE u16 ++var1 < #1234
    DO
        nop
    WHILE u16 --var1 >= #1234
    DO
        nop
    WHILE u16 --var1 > #0

;;; s16
@goto_target:
    IF s16 var1 = var2 GOTO @goto_target

    IF s16 var1 = var2
        nop
    END_IF
    IF s16 var1 = #1234
        nop
    END_IF

    IF s16 var1 <> var2
        nop
    END_IF
    IF s16 var1 <> #1234
        nop
    END_IF

    IF s16 var1 < var2
        nop
    END_IF
    IF s16 var1 < #1234
        nop
    END_IF

    IF s16 var1 > var2
        nop
    END_IF
    IF s16 var1 > #1234
        nop
    END_IF

    IF s16 var1 >= var2
        nop
    END_IF
    IF s16 var1 >= #1234
        nop
    END_IF

    IF s16 var1 <= var2
        nop
    END_IF
    IF s16 var1 <= #1234
        nop
    END_IF

        ;; prefix operators
    DO
        nop
    WHILE s16 ++var1 < #1234
    DO
        nop
    WHILE s16 --var1 >= #1234
    DO
        nop
    WHILE s16 --var1 > #0

;;; u24
@goto_target:
    IF u24 var1 = var2 GOTO @goto_target

    IF u24 var1 = var2
        nop
    END_IF
    IF u24 var1 = #1234
        nop
    END_IF

    IF u24 var1 <> var2
        nop
    END_IF
    IF u24 var1 <> #1234
        nop
    END_IF

    IF u24 var1 < var2
        nop
    END_IF
    IF u24 var1 < #1234
        nop
    END_IF

    IF u24 var1 > var2
        nop
    END_IF
    IF u24 var1 > #1234
        nop
    END_IF

    IF u24 var1 >= var2
        nop
    END_IF
    IF u24 var1 >= #1234
        nop
    END_IF

    IF u24 var1 <= var2
        nop
    END_IF
    IF u24 var1 <= #1234
        nop
    END_IF

        ;; prefix operators
    DO
        nop
    WHILE u24 ++var1 < #1234
    DO
        nop
    WHILE u24 ++var1 > #1234

;;; --------------------------------------------------
;;; Cheap Local Label Compatibility
;;; --------------------------------------------------

    DO
@cheap:
        BREAK_IF CS
        nop
        IF CS BREAK
        nop
        REDO_IF CS
        nop
        IF CS REDO
        nop
        CONTINUE_IF CS
        nop
        IF CS CONTINUE
        nop
        beq     @cheap
    WHILE A < #123

;;; --------------------------------------------------
;;; Nesting
;;; --------------------------------------------------

    DO
        nop
      IF A >= #5
        nop
      END_IF
        nop
    WHILE A < #33

;;; --------------------------------------------------
;;; Conjunctions
;;; --------------------------------------------------

    IF CS AND A = #5
        nop
    END_IF

    IF NOT CS AND A = #5
        nop
    END_IF

    IF CS AND NOT A = #5
        nop
    END_IF

    IF NOT CS AND NOT A = #5
        nop
    END_IF

    DO
        nop
    WHILE CS AND A = #5

    DO
        nop
    WHILE NOT CS AND A = #5

    DO
        nop
    WHILE CS AND NOT A = #5

    DO
        nop
    WHILE NOT CS AND NOT A = #5

;;; --------------------------------------------------
;;; Conjunction and IN operator
;;; --------------------------------------------------

    IF A IN #1, #2, #3 AND CS
        nop
    END_IF

    DO
        nop
    WHILE A IN #1, #2, #3 AND CS

    IF NOT A IN #1, #2, #3 AND CS
        nop
    END_IF

    DO
        nop
    WHILE NOT A IN #1, #2, #3 AND CS

;;; --------------------------------------------------
;;; Conjunction and BETWEEN operator
;;; --------------------------------------------------

    IF A BETWEEN #1, #9 AND CS
        nop
    END_IF

    DO
        nop
    WHILE A BETWEEN #1, #9 AND CS

    IF NOT A BETWEEN #1, #9 AND CS
        nop
    END_IF

    DO
        nop
    WHILE NOT A BETWEEN #1, #9 AND CS

;;; --------------------------------------------------
;;; Disjunctions
;;; --------------------------------------------------

    IF CS OR A = #5
        nop
    END_IF

    IF NOT CS OR A = #5
        nop
    END_IF

    IF CS OR  NOT A = #5
        nop
    END_IF

    IF NOT CS OR NOT A = #5
        nop
    END_IF

    DO
        nop
    WHILE CS OR A = #5

    DO
        nop
    WHILE NOT CS OR A = #5

    DO
        nop
    WHILE CS OR  NOT A = #5

    DO
        nop
    WHILE NOT CS OR NOT A = #5

;;; --------------------------------------------------
;;; Disjunction and IN operator
;;; --------------------------------------------------

    IF A IN #1, #2, #3 OR CS
        nop
    END_IF

    DO
        nop
    WHILE A IN #1, #2, #3 OR CS

    IF NOT A IN #1, #2, #3 OR CS
        nop
    END_IF

    DO
        nop
    WHILE NOT A IN #1, #2, #3 OR CS

;;; --------------------------------------------------
;;; Disjunction and BETWEEN operator
;;; --------------------------------------------------

    IF A BETWEEN #1, #9 OR CS
        nop
    END_IF

    DO
        nop
    WHILE A BETWEEN #1, #9 OR CS

    IF NOT A BETWEEN #1, #9 OR CS
        nop
    END_IF

    DO
        nop
    WHILE NOT A BETWEEN #1, #9 OR CS

;;; --------------------------------------------------
;;; Statements within conditions
;;; --------------------------------------------------

        ;; BIT
    IF bit var : NS
        nop
    END_IF
    IF BIT var : NS
        nop
    END_IF

        ;; LDA
    IF lda var : NS
        nop
    END_IF
    IF LDA var : NS
        nop
    END_IF

        ;; Arbitrary instructions
    DO
        nop
    WHILE jsr target : NS
    DO
        nop
    WHILE jsr target : NS

        ;; Multiple statements
    DO
        nop
    WHILE dex : dex : POS

    DO
        nop
    WHILE jsr target : jsr target : NS

        ;; Statements in "gotos"
    DO
        nop
        REDO_IF bit var : NS
        nop
        IF bit var : NS REDO
        nop
        CONTINUE_IF bit var : NS
        nop
        IF bit var : NS CONTINUE
        nop
        BREAK_IF bit var : NS
        nop
        IF bit var : NS BREAK
        nop
    WHILE POS

        ;; Macros in statements
    IF scmp16 var, var : POS
        nop
    END_IF
    IF scmp16 var, #kConstant : POS
        nop
    END_IF
        ;; Note that AS_BYTE{-1} will result in an assembly error
        ;; because ca65 passes the whole rest of the line as the arg,
        ;; since commas are the delimiter.
    IF scmp16 var, #AS_BYTE{-1} : POS
        nop
    END_IF

;;; ============================================================
;;; Control Flow Macros - Functions
;;; ============================================================

var:
target:
kConstant = 12
kClear = 0
kSet = 1

;;; CALL
        CALL    target

        CALL    target, A=#0
        CALL    target, A=#kConstant
        CALL    target, A=var
        CALL    target, A=table,x

        CALL    target, A=#0
        CALL    target, X=#0
        CALL    target, Y=#0
        CALL    target, AX=#0
        CALL    target, AY=#0
        CALL    target, XY=#0

        CALL    target, C=0
        CALL    target, C=1
        CALL    target, C=kClear
        CALL    target, C=kSet

        CALL    target, C=1
        CALL    target, D=1

        CALL    target, C=0, D=1, A=#0, X=#1, Y=#2
        CALL    target, Y=#kConstant, AX=var
        CALL    target, C=1, A=table,x, X=table,y

;;; TAIL_CALL
        TAIL_CALL target

        TAIL_CALL target, A=#0
        TAIL_CALL target, A=#kConstant
        TAIL_CALL target, A=var
        TAIL_CALL target, A=table,x

        TAIL_CALL target, A=#0
        TAIL_CALL target, X=#0
        TAIL_CALL target, Y=#0
        TAIL_CALL target, AX=#0
        TAIL_CALL target, AY=#0
        TAIL_CALL target, XY=#0

        TAIL_CALL target, C=0
        TAIL_CALL target, C=1
        TAIL_CALL target, C=kClear
        TAIL_CALL target, C=kSet

        TAIL_CALL target, C=1
        TAIL_CALL target, D=1

        TAIL_CALL target, C=0, D=1, A=#0, X=#1, Y=#2
        TAIL_CALL target, Y=#kConstant, AX=var
        TAIL_CALL target, C=1, A=table,x, X=table,y

;;; FALL_THROUGH_TO

        FALL_THROUGH_TO ft1
ft1:
        FALL_THROUGH_TO ft2, A=#1
ft2:
        FALL_THROUGH_TO ft3, A=#0
ft3:
        FALL_THROUGH_TO ft4, A=#kConstant
ft4:
        FALL_THROUGH_TO ft5, A=var
ft5:
        FALL_THROUGH_TO ft6, A=table,x
ft6:

        FALL_THROUGH_TO ft7, A=#0
ft7:
        FALL_THROUGH_TO ft8, X=#0
ft8:
        FALL_THROUGH_TO ft9, Y=#0
ft9:
        FALL_THROUGH_TO ft10, AX=#0
ft10:
        FALL_THROUGH_TO ft11, AY=#0
ft11:
        FALL_THROUGH_TO ft12, XY=#0
ft12:

        FALL_THROUGH_TO ft13, C=0
ft13:
        FALL_THROUGH_TO ft14, C=1
ft14:
        FALL_THROUGH_TO ft15, C=kClear
ft15:
        FALL_THROUGH_TO ft16, C=kSet
ft16:

        FALL_THROUGH_TO ft17, C=1
ft17:
        FALL_THROUGH_TO ft18, D=1
ft18:

        FALL_THROUGH_TO ft19, C=0, D=1, A=#0, X=#1, Y=#2
ft19:
        FALL_THROUGH_TO ft20, Y=#kConstant, AX=var
ft20:
        FALL_THROUGH_TO ft21, C=1, A=table,x, X=table,y
ft21:



;;; RETURN
        RETURN

        RETURN  A=#0
        RETURN  A=#kConstant
        RETURN  A=var
        RETURN  A=table,x

        RETURN  A=#0
        RETURN  X=#0
        RETURN  Y=#0
        RETURN  AX=#0
        RETURN  AY=#0
        RETURN  XY=#0

        RETURN  C=0
        RETURN  C=1
        RETURN  C=kClear
        RETURN  C=kSet

        RETURN  C=1
        RETURN  D=1

        RETURN  C=0, D=1, A=#0, X=#1, Y=#2
        RETURN  Y=#kConstant, AX=var
        RETURN  C=1, A=table,x, X=table,y

;;; IF ... RETURN

        IF CS RETURN

        IF CS RETURN A=#0
        IF CS RETURN A=#kConstant
        IF CS RETURN A=var
        IF CS RETURN A=table,x

        IF CS RETURN A=#0
        IF CS RETURN X=#0
        IF CS RETURN Y=#0
        IF CS RETURN AX=#0
        IF CS RETURN AY=#0
        IF CS RETURN XY=#0

        IF CS RETURN C=0
        IF CS RETURN C=1
        IF CS RETURN C=kClear
        IF CS RETURN C=kSet

        IF CS RETURN C=1
        IF CS RETURN D=1

        IF CS RETURN C=0, D=1, A=#0, X=#1, Y=#2
        IF CS RETURN Y=#kConstant, AX=var
        IF CS RETURN C=1, A=table,x, X=table,y

;;; IF ... THEN ...

        IF CS THEN nop
jump_target:
        IF CS THEN TAIL_CALL jump_target

;;; --------------------------------------------------
;;; Cheap Local Label Compatibility
;;; --------------------------------------------------

@cheap:
        CALL    target, A=#1
        TAIL_CALL target, A=#2
        RETURN  A=#3
        beq     @cheap


;;; --------------------------------------------------
;;; JUMP is not overly pessimistic
;;; --------------------------------------------------

short_target:
        IF NC JUMP short_target ; BPL $10
        IF NS JUMP short_target ; BMI $30
        IF CC JUMP short_target ; BCC $90
        IF CS JUMP short_target ; BCS $B0
        IF VC JUMP short_target ; BVC $50
        IF VS JUMP short_target ; BVS $70
        IF ZC JUMP short_target ; BNE $D0
        IF ZS JUMP short_target ; BEQ $F0

;;; --------------------------------------------------
;;; Long (backwards) branches
;;; --------------------------------------------------

long_target:

        IF NC GOTO long_target  ; BPL $10
        IF NS GOTO long_target  ; BMI $30
        IF CC GOTO long_target  ; BCC $90
        IF CS GOTO long_target  ; BCS $B0
        IF VC GOTO long_target  ; BVC $50
        IF VS GOTO long_target  ; BVS $70
        IF ZC GOTO long_target  ; BNE $D0
        IF ZS GOTO long_target  ; BEQ $F0

        IF NC JUMP long_forward_target  ; BMI $30
        IF NS JUMP long_forward_target  ; BPL $10
        IF CC JUMP long_forward_target  ; BCS $B0
        IF CS JUMP long_forward_target  ; BCC $90
        IF VC JUMP long_forward_target  ; BVS $70
        IF VS JUMP long_forward_target  ; BVC $50
        IF ZC JUMP long_forward_target  ; BEQ $F0
        IF ZS JUMP long_forward_target  ; BNE $D0

        .res    129

        IF NC GOTO long_target  ; BMI $30
        IF NS GOTO long_target  ; BPL $10
        IF CC GOTO long_target  ; BCS $B0
        IF CS GOTO long_target  ; BCC $90
        IF VC GOTO long_target  ; BVS $70
        IF VS GOTO long_target  ; BVC $50
        IF ZC GOTO long_target  ; BEQ $F0
        IF ZS GOTO long_target  ; BNE $D0

long_forward_target:

;;; ============================================================
;;; Assignment Expressions
;;; ============================================================


varA:   .word   1234
varB:   .word   4567
varC:   .word   9870

;;; u8
        SET u8 varB = varA
        SET u8 varB = #kConstant
        SET u8 varB = #12
        SET u8 varC = varA + varB
        SET u8 varC = #12 + varB
        SET u8 varC = varA + #12
        SET u8 varC = varA - varB
        SET u8 varC = #12 - varB
        SET u8 varC = varA - #12
        SET u8 varA += #12
        SET u8 varA -= #12

        SET u8 varA <<= #1
        SET u8 varA <<= #4
        SET u8 varA >>= #1
        SET u8 varA >>= #4

        SET u8 ++varA
        SET u8 --varA

;;; u16
        SET u16 varB = varA
        SET u16 varB = #kConstant
        SET u16 varB = #1234
        SET u16 varC = varA + varB
        SET u16 varC = #1234 + varB
        SET u16 varC = varA + #1234
        SET u16 varC = varA - varB
        SET u16 varA += varB
        SET u16 varA -= varB

        SET u16 varA <<= #1
        SET u16 varA <<= #4
        SET u16 varA >>= #1
        SET u16 varA >>= #4

        SET u16 AX = varA
        SET u16 XY = varA
        SET u16 varA = AX
        SET u16 varA = XY
        SET u16 varA += AX
        SET u16 varA += XY
        SET u16 varB = varA + AX
        SET u16 varB = varA + XY
        SET u16 varB = varA + XY
        SET u16 varB = AX + varA
        SET u16 varB = XY + varA
        SET u16 varA -= AX
        SET u16 varB = varA - AX

        SET u16 varA += u8 varB
        SET u16 varC = varA + u8 varB
        SET u16 varA -= u8 varB
        SET u16 varC = varA - u8 varB

        SET u16 ++varA
        SET u16 --varA

;;; s16
        SET s16 varB = varA
        SET s16 varC = varA + varB
        SET s16 varC = varA - varB
        SET s16 varA += varB
        SET s16 varA -= varB

        SET s16 varA <<= #1
        SET s16 varA <<= #4
        SET s16 varA >>= #1
        SET s16 varA >>= #4

        SET s16 AX = varA
        SET s16 XY = varA
        SET s16 varA = AX
        SET s16 varA = XY
        SET s16 varA += AX
        SET s16 varA += XY
        SET s16 varB = varA + AX
        SET s16 varB = varA + XY
        SET s16 varB = AX + varA
        SET s16 varB = XY + varA
        SET s16 varA -= AX
        SET s16 varB = varA - AX

        SET s16 varA += u8 varB
        SET s16 varC = varA + u8 varB
        SET s16 varA -= u8 varB
        SET s16 varC = varA - u8 varB

        SET u16 ++varA
        SET u16 --varA

;;; u24
        SET u24 varB = varA
        SET u24 varB = #$123456

        SET u24 ++varA

;;; u32
        SET u32 varB = varA
        SET u32 varB = #$12345678
        SET u32 varC = varA + varB
        SET u32 varC = varA - varB
        SET u32 varA += varB
        SET u32 varA -= varB

        SET u32 varA <<= #1
        SET u32 varA <<= #4
        SET u32 varA >>= #1
        SET u32 varA >>= #4

;;; Parenthesized expressions

        SET u16 (varC+4) = (varA+2) + (varB+3)
        SET u16 varB+1,x = (varA+1,x)

;;; Shifts with Constants

        SET u8 varA <<= #kConstant
        SET u8 varA >>= #kConstant

;;; Shifts with Y as loop counter

        SET u16 varA >>= #kConstant, USE_Y

;;; ============================================================
;;; Regression Tests
;;; ============================================================

      IF u8 varA >= varB AND u8 varA >= varB
        nop
      END_IF

;;; ============================================================
;;; Errors
;;; ============================================================

;;; Run bin/test_flow_warnings.pl to exercise these

.if 0
__BEGIN_CASES__
        RTS_IF                     ; RTS_IF: Empty expression
        RTS_IF CS X                ; RTS_IF: Unexpected token: 'X'
        RTS_IF CS,CC               ; RTS_IF: Unexpected token: ','
        RTS_IF A                   ; RTS_IF: Expected operator (=, <>, <, >=, IN, BETWEEN)
        RTS_IF A > #123            ; RTS_IF: Greater-than operator ('>') not supported
        RTS_IF A <= #123           ; RTS_IF: Less-than-or-equal operator ('<=') not supported
        RTS_IF A = 1               ; RTS_IF: Numeric literal in '=' comparison; did you mean '#1'?
        RTS_IF A = kConstant       ; RTS_IF: Constant in '=' comparison; did you mean '#kConstant'?
        RTS_IF A = ::kConstant     ; RTS_IF: Constant in '=' comparison; did you mean '#::kConstant'?
        RTS_IF A >= table,A        ; RTS_IF: Unexpected non-index register after comparison '>='
        RTS_IF A >= table,X,Y      ; RTS_IF: Unexpected arguments after comparison '>='
        RTS_IF A BETWEEN           ; RTS_IF: Expected argument(s) after 'BETWEEN'
        RTS_IF A BETWEEN 0         ; RTS_IF: Numeric literal in 'BETWEEN' comparison; did you mean '#0'?
        RTS_IF A BETWEEN a         ; RTS_IF: Expected two arguments for 'BETWEEN'
        RTS_IF A BETWEEN a,b,c     ; RTS_IF: Expected two arguments for 'BETWEEN'
        RTS_IF A BETWEEN '0', #'9' ; RTS_IF: Expected immediate 1st argument for 'BETWEEN'
        RTS_IF A BETWEEN #'0', '9' ; RTS_IF: Expected immediate 2nd argument for 'BETWEEN'
        RTS_IF A IN                ; RTS_IF: Expected argument(s) after 'IN'
        RTS_IF aa >= #1            ; RTS_IF: Expected end-of-statement (':'); did you forget a type prefix ('u8', etc)?
        RTS_IF A IN #0 #1          ; Expected 'end-of-line' but found '#'
        RTS_IF BIT var             ; RTS_IF: Expected end-of-statement (':'); did you forget a type prefix ('u8', etc)?
        RTS_IF BIT var :           ; RTS_IF: Expected condition after end-of-statement (':')
        RTS_IF A = ++var           ; RTS_IF: Unexpected '++' (only supported at start of typed comparison)
        RTS_IF A = var++           ; RTS_IF: Unexpected '++' (only supported at start of typed comparison)

        RTS_IF u16                 ; RTS_IF: Expected argument(s) after type 'u16'
        RTS_IF u16 var             ; RTS_IF: Expected operator (=, <>, <, <=, >, >=)
        RTS_IF u16 var <           ; RTS_IF: Expected argument(s) after operator '<'
        RTS_IF u16 var < #123,456  ; RTS_IF: Unexpected non-index register after comparison '<'
        RTS_IF u16 var < 123       ; RTS_IF: Numeric literal in '<' comparison; did you mean '#123'?
        RTS_IF u16 var < kConstant ; RTS_IF: Constant in '<' comparison; did you mean '#kConstant'?
        RTS_IF u16 var < kConstant+1 ; RTS_IF: Constant in '<' comparison; did you mean '#kConstant'?
        RTS_IF u16 var < ::kConstant ; RTS_IF: Constant in '<' comparison; did you mean '#::kConstant'?
        RTS_IF u8 var++ = #5       ; RTS_IF: Unexpected '++' (only supported at start of typed comparison)
        RTS_IF u8 var-- = #5       ; RTS_IF: Unexpected '--' (only supported at start of typed comparison)
        RTS_IF u8 var = --var      ; RTS_IF: Unexpected '--' (only supported at start of typed comparison)
        RTS_IF u8 var = ++var      ; RTS_IF: Unexpected '++' (only supported at start of typed comparison)

        CALL    target, FOO=        ; CALL: Expected 'reg=...', saw identifier ('FOO')
        CALL    target, A           ; CALL: Expected '=' after register 'A'
        CALL    target, A=          ; CALL: Expected expression after 'A='
        CALL    target, A=0         ; CALL: Numeric literal in 'A=expr' assignment; did you mean '#0'?
        CALL    target, A=kConstant ; CALL: Constant in 'A=expr' assignment; did you mean '#kConstant'?
        CALL    target, A=::kConstant ; CALL: Constant in 'A=expr' assignment; did you mean '#::kConstant'?
        CALL    target, C=1 bad     ; CALL: Unexpected tokens after 'C=...'
        CALL    target, C=var       ; CALL: Expected constant expression after 'C='

        FALL_THROUGH_TO target      ; FALL_THROUGH_TO: Target not adjacent: 'target'

        IF NS GOTO                  ; IF: Expected target after GOTO
        IF NS JUMP                  ; IF: Expected target after JUMP
        IF NS BREAK label           ; IF: Expected nothing after BREAK, saw identifier ('label')
        IF NS CONTINUE label        ; IF: Expected nothing after CONTINUE, saw identifier ('label')
        IF NS REDO label            ; IF: Expected nothing after REDO, saw identifier ('label')

        SET                         ; SET: Expected type (u8,u16,s16,u24,u32)
        SET A                       ; SET: Expected type (u8,u16,s16,u24,u32), saw register 'A'
        SET , u8                    ; SET: Expected type (u8,u16,s16,u24,u32), saw comma (',')
        SET u16                     ; SET: Expected assignment target
        SET u16 target              ; SET: Expected assignment operator (=, +=, -=, <<=, >>=)
        SET u16 target =            ; SET: Expected argument(s) after operator '='
        SET u16 target = varA +     ; SET: Expected argument(s) after operator '+'
        SET u16 target += varA + varB ; SET: Unexpected expression after assignment op ('+=')
        SET u16 target += 1         ; SET: Numeric literal after '+='; did you mean '#1'?
        SET u16 target += kConstant ; SET: Constant after '+='; did you mean '#kConstant'?
        SET u16 target += ::kConstant ; SET: Constant after '+='; did you mean '#::kConstant'?
        SET u16 target = 1 + varB   ; SET: Numeric literal after '='; did you mean '#1'?
        SET u16 target = kConstant + varB ; SET: Constant after '='; did you mean '#kConstant'?
        SET u16 target = ::kConstant + varB ; SET: Constant after '='; did you mean '#::kConstant'?
        SET u16 target = varA + 1   ; SET: Numeric literal in '+' expression; did you mean '#1'?
        SET u16 target = varA + kConstant ; SET: Constant in '+' expression; did you mean '#kConstant'?
        SET u16 target = varA + kConstant+1 ; SET: Constant in '+' expression; did you mean '#kConstant'?
        SET u16 target = varA + ::kConstant ; SET: Constant in '+' expression; did you mean '#::kConstant'?

        SET u16 target <<= 1             ; SET: Numeric literal after '<<='; did you mean '#1'?
        SET u16 target <<= kConstant     ; SET: Constant after '<<='; did you mean '#kConstant'?
        SET u16 target <<= ::kConstant     ; SET: Constant after '<<='; did you mean '#::kConstant'?
        SET u16 target <<= varA          ; SET: Expected immediate argument for '<<='
        SET u16 target <<= #kNonConstant ; SET: Expected constant expression after '<<='
        SET u16 target <<= #0            ; SET: Expected non-zero count

        SET u24 --target                ; SET: dec24 not defined
        SET u32 ++target                ; SET: inc32 not defined
        SET u32 --target                ; SET: dec32 not defined

        SET u16 varA -= XY              ; SET: subxy not defined

        SET u24 --varA                  ; SET: dec24 not defined
        SET u32 ++varA                  ; SET: inc32 not defined
        SET u32 --varA                  ; SET: dec32 not defined

        SET u24 varA += varB            ; SET: add24 not defined
        SET u24 varA -= varB            ; SET: sub24 not defined
        SET u24 varA = varB + varC      ; SET: add24 not defined
        SET u24 varA = varB - varC      ; SET: sub24 not defined

        IF u16 (target),y > #$1234 JUMP target ; IF: indirect indexed not supported with u16
        IF s16 (target),y > #$1234 JUMP target ; IF: indirect indexed not supported with s16
        IF u24 (target),y > #$1234 JUMP target ; IF: indirect indexed not supported with u24
__END_CASES__
.endif
