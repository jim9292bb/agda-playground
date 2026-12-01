data N : Set where
  z : N
  s : N -> N

g : N
g = {! s {! z !} !}
