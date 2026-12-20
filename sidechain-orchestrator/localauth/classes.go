package localauth

import (
	"fmt"
	"iter"

	connectv2 "connectrpc.com/connect/v2"
)

// CheckClasses returns an error for the first procedure in specs that has no
// web session class.
func CheckClasses(classified func(procedure string) bool, specs ...iter.Seq[connectv2.Spec]) error {
	for _, seq := range specs {
		for spec := range seq {
			if !classified(spec.Procedure) {
				return fmt.Errorf("%s has no web session class", spec.Procedure)
			}
		}
	}
	return nil
}
