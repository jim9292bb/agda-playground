data N : Set where
  z : N
  s : N -> N

data Bool : Set where
  true false : Bool

twice : N -> N
twice n = n
twice z = z

g : N
g = {! s true !}
