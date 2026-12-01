data N : Set where
  zero : N
  suc  : N -> N

record Sigma (A : Set1) (B : A -> Set) : Set1 where
  constructor _,_
  field
    fst : A
    snd : B fst

test : Sigma Set (\ A -> A -> N)
test = {! !} , (\ x -> {! !})
