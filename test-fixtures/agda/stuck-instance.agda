data N : Set where
  z : N

data B : Set where
  tt : B

record Show (A : Set) : Set where
  field show : A -> N
open Show {{...}}

instance
  showN : Show N
  showN = record { show = \ x -> x }

  showB : Show B
  showB = record { show = \ _ -> z }

-- The argument's type is unknown, so the instance search is stuck.
t : N
t = show _
