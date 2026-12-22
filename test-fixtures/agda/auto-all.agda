data N : Set where
  z : N
  s : N -> N

data Empty : Set where

record Pair (A B : Set) : Set where
  constructor _,_
  field
    fst : A
    snd : B

idN : N -> N
idN n = ?

pair : {A B : Set} -> A -> B -> Pair A B
pair a b = ?

stuck : Empty
stuck = ?

apply : {A B : Set} -> (A -> B) -> A -> B
apply f x = ?
