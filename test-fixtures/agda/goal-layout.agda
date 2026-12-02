data N : Set where
  z : N
  s : N -> N

infixl 6 _+_
_+_ : N -> N -> N
z + m = m
s n + m = s (n + m)

infix 4 _==_
data _==_ (n : N) : N -> Set where
  refl : n == n

flip : (n m : N) -> (n + s m == s (n + m)) -> s (n + m) == n + s m
flip n m IH = {! IH !}

long : (reassociate-four-summands : (a b c d : N) -> a + b + c + d == a + (b + (c + d)))
  -> (assoc : (a b c : N) -> a + b + c == a + (b + c)) -> (n : N)
  -> (a b c d : N) -> a + b + c + d == a + (b + (c + d))
long reassociate-four-summands assoc n = {!   !}

multi : (f : (first second third fourth : N) -> first + second + third + fourth == first + (second + (third + fourth)) -> first == second -> N) -> N
multi f = {!   !}

empty : N
empty = {!   !}

g4 g5 g6 g7 g8 g9 g10 : N
g4 = {!   !}
g5 = {!   !}
g6 = {!   !}
g7 = {!   !}
g8 = {!   !}
g9 = {!   !}
g10 = {!   !}
