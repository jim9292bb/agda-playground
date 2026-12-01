module source where

data Bool : Set where
  true false : Bool

h : Bool → Bool
h true = true
h false = false
h x = x

postulate P : Set
{-# POLARITY P #-}
