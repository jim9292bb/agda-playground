data N : Set where
  z : N
  s : N -> N

f : N -> N
f z = z
f (s n) = n

data T : N -> Set where
  t : (n : N) -> T n

-- Solved as f (s z), which simplifies to z.
x : T (f (s z))
x = t ?
