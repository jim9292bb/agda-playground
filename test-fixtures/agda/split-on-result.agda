data N : Set where
  z : N
  s : N -> N

record R : Set where
  field
    a : N
    b : N
open R

r : R
r = ?
