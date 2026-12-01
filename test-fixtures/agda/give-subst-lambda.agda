open import Agda.Primitive

infix 4 _≡_

data _≡_ {a : Level} {A : Set a} : A → A → Set a where
  refl : ∀(x : A) → x ≡ x

J-rule : {a b : Level} {A : Set a}
       → ∀(C : (x y : A) → (p : x ≡ y) → Set b)
       → (∀(x : A) → C x x (refl x))
       → (x y : A)
       → (p : x ≡ y)
       → C x y p
J-rule C P x y (refl x₁) = P x

≡-symm : {a : Level} {A : Set a} {x y : A}
       → x ≡ y
       → y ≡ x
≡-symm {x = x} {y = y} p = J-rule (λ x y p → y ≡ x) (λ x → refl x) x y p

≡-cong : {a b : Level} {A : Set a} {B : Set b}
       → (f : A → B)
       → {x y : A}
       → x ≡ y
       → f x ≡ f y
≡-cong f {x = x} {y = y} p =
  J-rule
    (λ x y _ → f x ≡ f y)
    (λ x → refl (f x))
    x y p

≡-subst : {a b : Level} {A : Set a} {x y : A}
        → (F : A → Set b)
        → x ≡ y
        → F x
        → F y
≡-subst {x = x} {y = y} F p u =
  J-rule
    (λ x y _ → F x → F y)
    (λ x u → u)
    x y p u

data ℕ : Set where
  zero : ℕ
  suc  : ℕ → ℕ

ℕ-rec : {b : Level}
      → (C : ℕ → Set b)
      → C zero
      → ((n : ℕ) → C n → C (suc n))
      → (n : ℕ)
      → C n
ℕ-rec C P Q zero    = P
ℕ-rec C P Q (suc n) = Q n (ℕ-rec C P Q n)

infixl 6 _+_

_+_ : ℕ → ℕ → ℕ
n + m =
  ℕ-rec
    (λ _ → ℕ)
    m
    (λ n r → suc r)
    n

plus-zero : (n : ℕ) → n + zero ≡ n
plus-zero n =
  ℕ-rec
    (λ n → n + zero ≡ n)
    (refl zero)
    (λ n IH → ≡-cong suc IH)
    n

plus-suc : (n m : ℕ) → n + suc m ≡ suc (n + m)
plus-suc n m =
  ℕ-rec
    (λ n → n + suc m ≡ suc (n + m))
    (refl (suc m))
    (λ n IH → ≡-cong suc IH)
    n

+-symm : ∀{x y : ℕ} → x + y ≡ y + x
+-symm {x = x} {y = y} = ℕ-rec (λ x → x + y ≡ y + x) (≡-symm (plus-zero y)) (λ x p → ≡-subst {! λ n → suc x + y ≡ n  !} (plus-suc y x) {!   !}) x
